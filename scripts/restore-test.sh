#!/usr/bin/env bash
# =============================================================================
# restore-test.sh - proves the backup can actually be restored
#
#   1. restores selected files from the latest snapshot into /tmp/restore-test-<date>
#   2. compares their checksums with the live files
#   3. writes a short report (keep it as evidence for audits / the portfolio)
#
# A backup that has never been restored is only a hope.
# Usage:  sudo ./restore-test.sh [file ...]    default: /etc/hostname /etc/ssh/sshd_config /etc/fstab
# =============================================================================
set -euo pipefail

ENV_FILE="/etc/northwind-backup.env"
[[ $EUID -eq 0 ]] || { echo "Run as root." >&2; exit 1; }
# shellcheck source=/dev/null
source "$ENV_FILE"
export RESTIC_REPOSITORY RESTIC_PASSWORD_FILE

FILES=("$@")
[[ ${#FILES[@]} -gt 0 ]] || FILES=(/etc/hostname /etc/ssh/sshd_config /etc/fstab)

TARGET="/tmp/restore-test-$(date +%Y%m%d-%H%M%S)"
REPORT="/var/log/northwind-restore-test.log"
mkdir -p "$TARGET"

SNAP=$(restic snapshots --latest 1 --json | python3 -c 'import json,sys; print(json.load(sys.stdin)[-1]["short_id"])')
START=$(date +%s)

INCLUDES=()
for f in "${FILES[@]}"; do INCLUDES+=(--include "$f"); done
restic restore "$SNAP" --target "$TARGET" "${INCLUDES[@]}"

PASS=0; FAIL=0
for f in "${FILES[@]}"; do
  if [[ -f "$TARGET$f" ]] && cmp -s "$f" "$TARGET$f"; then
    echo "  OK    $f"; PASS=$((PASS + 1))
  else
    echo "  DIFF  $f (changed since the backup, or missing in snapshot)"; FAIL=$((FAIL + 1))
  fi
done

DURATION=$(( $(date +%s) - START ))
LINE="$(date '+%F %T') snapshot=$SNAP files=${#FILES[@]} ok=$PASS diff=$FAIL duration=${DURATION}s target=$TARGET"
echo "$LINE" | tee -a "$REPORT"

rm -rf "$TARGET"
[[ $FAIL -eq 0 ]] || exit 2
