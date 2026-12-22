#!/usr/bin/env bash
# backups watch: a failed backup job in the last two days (fail), and each
# guest whose newest backup is older than PVE_BACKUP_MAX_AGE days (warn;
# 7 by default; 0 turns that off). Read-only.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
days=${PVE_BACKUP_MAX_AGE:-7}
case "$days" in ''|*[!0-9]*) h9g_check warn "PVE_BACKUP_MAX_AGE is not a number of days: $days"; days=7 ;; esac
backup_load
now=$(date +%s)
failed=$(ssh_run "pvesh get /nodes/\$(hostname)/tasks --typefilter vzdump --errors 1 --since $((now - 172800)) --output-format json 2>/dev/null \
  | perl -MJSON::PP -e 'local \$/; my \$d = eval { decode_json(<STDIN>) } || []; print \"\$_->{id}\t\$_->{status}\n\" for @\$d' 2>/dev/null" || true)
bad=0
while IFS=$'\t' read -r id status; do
  [ -n "$id" ] || continue
  bad=1; h9g_check fail "a backup failed: ${status:-error}" "${id:+vm/$id}"
done <<<"$failed"
[ "$bad" = 1 ] || h9g_check ok "no backup job failed in the last two days"
[ "$days" != 0 ] || exit 0
guests=$(ssh_run "pct list 2>/dev/null | awk 'NR > 1 { print \"ct/\" \$1 }'; qm list 2>/dev/null | awk 'NR > 1 { print \"vm/\" \$1 }'")
old=0
while IFS= read -r g; do
  [ -n "$g" ] || continue
  newest=$(printf '%s\n' "$BACKUP_ROWS" | awk -F'\t' -v g="$g" '$3 == g { print $5 }' | sort | tail -n 1)
  if [ -z "$newest" ]; then
    old=1; h9g_check warn "no backup on ${SSH_DEST}'s backup storages" "$g"; continue
  fi
  t=$(date -d "$newest" +%s 2>/dev/null || date -j -f '%Y-%m-%d %H:%M:%S' "${newest:0:19}" +%s 2>/dev/null || echo "$now")
  if [ $(( (now - t) / 86400 )) -ge "$days" ]; then
    old=1; h9g_check warn "the newest backup is from ${newest:0:16}, over $days days ago" "$g"
  fi
done <<<"$guests"
[ "$old" = 1 ] || h9g_check ok "every guest has a backup from the last $days days"
