#!/usr/bin/env bash
# snapshots watch: each guest with more of h9g's safety snapshots
# (h9g-auto-*, STANDARD.md §7.7 rule 3) than PVE_SAFETY_SNAPSHOTS (3) is a
# warning: they keep disk space until removed. Read-only.
set -euo pipefail
# shellcheck disable=SC2034  # read by lib/pve.sh
PVE_ON=list
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
keep=${PVE_SAFETY_SNAPSHOTS:-3}
case "$keep" in ''|*[!0-9]*) h9g_check warn "PVE_SAFETY_SNAPSHOTS is not a number: $keep"; keep=3 ;; esac
counts=$(snap_rows "" | ssh_script | awk -F'\t' '$1 == "row" && $4 ~ /^h9g-auto-/ { n[$3]++ } END { for (g in n) print g "\t" n[g] }' | sort)
many=0
while IFS=$'\t' read -r g n; do
  [ -n "$g" ] || continue
  if [ "$n" -gt "$keep" ]; then
    many=1; h9g_check warn "$n safety snapshots (h9g-auto-*), more than $keep: remove the old ones (Ctrl-D in snapshots)" "$g"
  fi
done <<<"$counts"
[ "$many" = 1 ] || h9g_check ok "no guest has more than $keep safety snapshots"
