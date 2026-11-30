#!/usr/bin/env bash
# =============================================================================
# backup.sh - nightly encrypted backup of NW-LNX01 with restic
#
#   What:   /etc, /home, Uptime Kuma data, Zammad backup volume
#   Where:  restic repository from /etc/northwind-backup.env (second disk, NAS or S3)
#   Keep:   7 daily, 4 weekly, 6 monthly snapshots
#   Check:  integrity check of 5 % of the data every Sunday
#   Report: success/failure pushed to an Uptime Kuma "push" monitor (optional)
#
# Usage:  sudo ./backup.sh            (normally started by backup.timer)
#         sudo ./backup.sh --dry-run
# =============================================================================
set -euo pipefail

ENV_FILE="/etc/northwind-backup.env"
DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

log() { printf '%s [backup] %s\n' "$(date '+%F %T')" "$*"; }

[[ $EUID -eq 0 ]] || { echo "Run as root." >&2; exit 1; }
[[ -r "$ENV_FILE" ]] || { echo "Missing $ENV_FILE (copy config/backup.env.example)." >&2; exit 1; }
# shellcheck source=/dev/null
source "$ENV_FILE"
: "${RESTIC_REPOSITORY:?set in $ENV_FILE}"
: "${RESTIC_PASSWORD_FILE:?set in $ENV_FILE}"
export RESTIC_REPOSITORY RESTIC_PASSWORD_FILE

BACKUP_PATHS=(
  /etc
  /home
  /opt/uptime-kuma/data
  "${ZAMMAD_BACKUP_DIR:-/var/lib/docker/volumes/zammad-docker-compose_zammad-backup/_data}"
)
KUMA_CONTAINER="${KUMA_CONTAINER:-uptime-kuma}"

push_status() {   # $1 = up|down, $2 = message
  [[ -n "${KUMA_PUSH_URL:-}" ]] || return 0
  curl -fsS -m 10 --get --data-urlencode "status=$1" --data-urlencode "msg=$2" "$KUMA_PUSH_URL" >/dev/null || true
}

restart_kuma() {
  if docker ps -a --format '{{.Names}}' | grep -qx "$KUMA_CONTAINER"; then
    docker start "$KUMA_CONTAINER" >/dev/null && log "Uptime Kuma started again"
  fi
}

on_error() {
  local line=$1
  log "FAILED at line $line"
  restart_kuma
  push_status down "Backup failed at line $line on $(hostname)"
  exit 1
}
trap 'on_error $LINENO' ERR

# Only back up paths that exist (e.g. Zammad not installed yet)
EXISTING=()
for p in "${BACKUP_PATHS[@]}"; do
  if [[ -e "$p" ]]; then EXISTING+=("$p"); else log "skip (not found): $p"; fi
done

if [[ $DRY_RUN -eq 1 ]]; then
  log "Dry run: would back up ${EXISTING[*]} to $RESTIC_REPOSITORY"
  restic backup --dry-run --verbose "${EXISTING[@]}"
  exit 0
fi

# First run: create the repository
if ! restic cat config >/dev/null 2>&1; then
  log "Initialising new restic repository"
  restic init
fi

# Uptime Kuma uses SQLite: stop it for a consistent copy (about 1 minute at night)
if docker ps --format '{{.Names}}' | grep -qx "$KUMA_CONTAINER"; then
  log "Stopping $KUMA_CONTAINER for a consistent database copy"
  docker stop "$KUMA_CONTAINER" >/dev/null
fi

log "Backing up: ${EXISTING[*]}"
restic backup --tag nightly --exclude-caches --one-file-system "${EXISTING[@]}"
restart_kuma

log "Applying retention policy"
restic forget --tag nightly --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune

if [[ $(date +%u) -eq 7 ]]; then
  log "Sunday: verifying 5 % of repository data"
  restic check --read-data-subset=5%
fi

SNAP=$(restic snapshots --latest 1 --compact | awk '/nightly/ {print $1}' | tail -n1)
log "Backup OK, latest snapshot ${SNAP:-unknown}"
push_status up "OK snapshot ${SNAP:-?}"
