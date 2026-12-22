#!/usr/bin/env bash
# backups list: every archive on this host's backup storages, a row each (SIZE in units).
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
backup_load
printf '%s\n' "$BACKUP_ROWS" | while IFS=$'\t' read -r _ id guest storage taken size format; do
  [ -n "$id" ] || continue
  h9g_row "$id" "$guest" "$storage" "$taken" "$(human "${size:-0}")" "$format"
done
