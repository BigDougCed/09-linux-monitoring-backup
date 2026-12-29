# 1 – Server setup & hardening

## Install
Ubuntu Server 26.04 LTS on NW-LNX01 (project 01): static IP `10.10.10.20/24`, gateway `10.10.10.1`, DNS `10.10.10.10`, search domain `corp.northwind.internal`, **OpenSSH server** selected during setup, user `cedric`.

**Hyper-V (lab):** Gen 2, 2 vCPU, 2 GB fixed RAM, 30 GB, switch *Northwind-LAN*. Secure Boot template must be **`MicrosoftUEFICertificateAuthority`**: with the default *Microsoft Windows* template, Ubuntu doesn't boot. After setup, eject the ISO and set the disk as first boot device.

## SSH key (from your Windows PC)
```powershell
ssh-keygen -t ed25519 -C "cedric@northwind-lab"
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh cedric@10.10.10.20 "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
ssh cedric@10.10.10.20      # should log in without a password
```

## Hardening
```bash
git clone https://github.com/BigDougCed/09-linux-monitoring-backup.git
cd 09-linux-monitoring-backup
sudo ./scripts/harden-ubuntu.sh --admin-user cedric --dry-run   # preview
sudo ./scripts/harden-ubuntu.sh --admin-user cedric
```
**Keep the current SSH session open** and test a new login in a second window before closing it.

| Check | Command | Expected |
|---|---|---|
| Firewall | `sudo ufw status verbose` | Default deny incoming; 22, 3001, 8080 from 10.10.10.0/24 |
| SSH | `sudo sshd -T \| grep -Ei 'permitroot\|passwordauth\|allowusers'` | `permitrootlogin no`, `passwordauthentication no`, `allowusers cedric` |
| Root login | `ssh root@10.10.10.20` | Permission denied |
| fail2ban | 6 wrong passwords from NW-WS-001, then `sudo fail2ban-client status sshd` | NW-WS-001's IP in *Banned IP list* |
| Auto updates | `systemctl status unattended-upgrades`, `/var/log/unattended-upgrades/` | Active |

## ⚠️ Gotcha: Docker bypasses UFW
Docker writes its own iptables rules for published ports (`-p 3001:3001`). Those rules are evaluated **before** UFW's, so a port can be reachable even though UFW "denies" it. This is a common trap. Mitigations:
1. Publish only on the internal IP: `"10.10.10.20:3001:3001"` (used in [compose.yaml](../docker/uptime-kuma/compose.yaml))
2. Or filter in the `DOCKER-USER` iptables chain, which Docker leaves for admins
3. Or put a reverse proxy in front and don't publish container ports at all

Test from outside the allowed network: `Test-NetConnection 10.10.10.20 -Port 3001` from a host in another subnet.

## Install Docker + Uptime Kuma
Docker installation: see [project 06 › docs/01-setup.md](https://github.com/BigDougCed/06-helpdesk-ticketing-zammad/blob/main/docs/01-setup.md).
```bash
sudo mkdir -p /opt/uptime-kuma && sudo cp docker/uptime-kuma/compose.yaml /opt/uptime-kuma/
cd /opt/uptime-kuma && sudo docker compose up -d
```
Open `http://10.10.10.20:3001` and create the admin account.

## Lab notes (2026-12-29)
- fail2ban test from NW-WS-001, never from the admin PC (a ban would lock the admin out for an hour): `1..6 | % { ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=5 root@10.10.10.20 exit }`. The first try with only `BatchMode=yes` failed with *Host key verification failed* before any login attempt, so fail2ban counted nothing.
- Log timestamps are UTC by default: `sudo timedatectl set-timezone Europe/Berlin` makes them match the Windows machines and the ticket times.
