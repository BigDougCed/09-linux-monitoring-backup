#!/usr/bin/env bash
# =============================================================================
# harden-ubuntu.sh - baseline hardening for NW-LNX01 (Ubuntu Server 24.04 / 26.04 LTS)
#
#   - installs updates and enables automatic security updates
#   - SSH: no root login, key-only login (only if the admin already has a key), fewer retries
#   - UFW firewall: deny incoming by default, allow SSH and lab services from the lab subnet only
#   - fail2ban for SSH brute-force protection
#   - a few kernel network hardening settings
#
# Usage:  sudo ./harden-ubuntu.sh --admin-user cedric [--allow-net 10.10.10.0/24] [--dry-run]
# Safe to run more than once.
# =============================================================================
set -euo pipefail

ADMIN_USER=""
ALLOW_NET="10.10.10.0/24"
DRY_RUN=0
SERVICE_PORTS=(3001 8080)   # Uptime Kuma, Zammad

log()  { printf '\e[32m[+]\e[0m %s\n' "$*"; }
warn() { printf '\e[33m[!]\e[0m %s\n' "$*"; }
die()  { printf '\e[31m[x]\e[0m %s\n' "$*" >&2; exit 1; }
run()  { if [[ $DRY_RUN -eq 1 ]]; then echo "    (dry-run) $*"; else "$@"; fi; }

usage() { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --admin-user) ADMIN_USER="${2:-}"; shift 2 ;;
    --allow-net)  ALLOW_NET="${2:-}"; shift 2 ;;
    --dry-run)    DRY_RUN=1; shift ;;
    -h|--help)    usage ;;
    *)            die "Unknown option: $1" ;;
  esac
done

[[ $EUID -eq 0 ]] || die "Run as root (sudo)."
[[ -n "$ADMIN_USER" ]] || die "--admin-user is required."
id "$ADMIN_USER" &>/dev/null || die "User '$ADMIN_USER' does not exist."
[[ "$ALLOW_NET" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}/[0-9]{1,2}$ ]] || die "--allow-net must look like 10.10.10.0/24"

# --- 1. Updates ---------------------------------------------------------------
log "Installing updates and packages"
export DEBIAN_FRONTEND=noninteractive
run apt-get update -q
run apt-get -y -q upgrade
run apt-get -y -q install unattended-upgrades fail2ban ufw

log "Enabling automatic security updates"
if [[ $DRY_RUN -eq 0 ]]; then
  cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
fi

# --- 2. SSH -----------------------------------------------------------------------
ADMIN_HOME=$(getent passwd "$ADMIN_USER" | cut -d: -f6)
PASSWORD_AUTH="yes"
if [[ -s "$ADMIN_HOME/.ssh/authorized_keys" ]]; then
  PASSWORD_AUTH="no"
  log "SSH key found for $ADMIN_USER: disabling password login"
else
  warn "No SSH key in $ADMIN_HOME/.ssh/authorized_keys: password login stays ON."
  warn "Add a key (ssh-copy-id $ADMIN_USER@<server>) and run this script again."
fi

log "Writing SSH hardening drop-in"
if [[ $DRY_RUN -eq 0 ]]; then
  cat > /etc/ssh/sshd_config.d/10-northwind-hardening.conf <<EOF
# Managed by harden-ubuntu.sh
PermitRootLogin no
PasswordAuthentication ${PASSWORD_AUTH}
KbdInteractiveAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
LoginGraceTime 30
X11Forwarding no
AllowUsers ${ADMIN_USER}
ClientAliveInterval 300
ClientAliveCountMax 2
EOF
  sshd -t || die "sshd config test failed. Not reloading. Check /etc/ssh/sshd_config.d/"
  systemctl reload ssh || systemctl restart ssh
fi

# --- 3. Firewall ------------------------------------------------------------------
log "Configuring UFW (allow from $ALLOW_NET only)"
run ufw default deny incoming
run ufw default allow outgoing
run ufw allow from "$ALLOW_NET" to any port 22 proto tcp comment 'SSH from lab'
for port in "${SERVICE_PORTS[@]}"; do
  run ufw allow from "$ALLOW_NET" to any port "$port" proto tcp comment 'lab service'
done
run ufw --force enable
warn "Docker publishes container ports through its own iptables rules and bypasses UFW."
warn "See docs/01-server-setup.md: bind containers to the LAN IP or use the DOCKER-USER chain."

# --- 4. fail2ban -------------------------------------------------------------------
log "Configuring fail2ban for SSH"
if [[ $DRY_RUN -eq 0 ]]; then
  cat > /etc/fail2ban/jail.d/10-sshd.local <<'EOF'
[sshd]
enabled  = true
backend  = systemd
maxretry = 5
findtime = 10m
bantime  = 1h
EOF
  systemctl enable --now fail2ban
  systemctl restart fail2ban
fi

# --- 5. Kernel network settings ----------------------------------------------------
log "Applying sysctl hardening"
if [[ $DRY_RUN -eq 0 ]]; then
  cat > /etc/sysctl.d/90-northwind-hardening.conf <<'EOF'
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.all.rp_filter = 1
net.ipv4.tcp_syncookies = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
kernel.dmesg_restrict = 1
EOF
  sysctl --system >/dev/null
fi

# --- Summary -----------------------------------------------------------------------
echo
log "Done. Check:"
echo "    sudo ufw status verbose"
echo "    sudo fail2ban-client status sshd"
echo "    sudo sshd -T | grep -Ei 'permitrootlogin|passwordauthentication|allowusers'"
echo "    systemctl status unattended-upgrades"
warn "Keep your current SSH session open and test a NEW login before you log out."
