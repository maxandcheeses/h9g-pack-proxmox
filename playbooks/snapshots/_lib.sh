# shellcheck shell=bash
# shellcheck disable=SC2034  # SNAP, TAKEN and the rest are read by the actions
# What the snapshots actions share (docs/STANDARD.md §7.3): the pack's
# lib/pve.sh (the connection, and on a guest VMID, KIND, TOOL, WHAT and
# STATUS). A snapshot row's id is VMID@NAME; create names its guest with
# --guest. list sets PVE_ON=list first.
if [ "${PVE_ON:-}" != list ]; then
  if [ -n "${H9G_IN_GUEST:-}" ]; then
    H9G_TARGET=$H9G_IN_GUEST
  else
    SNAP_ID=${H9G_TARGET:-}
    case "$SNAP_ID" in
      [0-9]*@[A-Za-z]*) ;;
      *) printf 'h9g: not a snapshot (VMID@NAME): %s\n' "$SNAP_ID" >&2; exit 2 ;;
    esac
    SNAP=${SNAP_ID#*@} H9G_TARGET=${SNAP_ID%%@*}
    case "$SNAP" in *[!A-Za-z0-9_-]*) printf 'h9g: not a snapshot name: %s\n' "$SNAP" >&2; exit 2 ;; esac
  fi
  unset H9G_ROW_KIND
fi
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"

# snap_rows [VMID] -> the remote sh script printing a `row` line per snapshot:
# ID GUEST NAME TAKEN CURRENT DESCRIPTION (of one guest, or of every one
# here). TAKEN: listsnapshot's local time, with the host's zone when its date can say it.
snap_rows() {
  printf 'only=%s\n' "${1:-}"
  cat <<'REMOTE'
for kt in "ct pct" "vm qm"; do
  set -- $kt; kind=$1 tool=$2
  command -v "$tool" >/dev/null 2>&1 || continue
  for id in $("$tool" list 2>/dev/null | awk 'NR > 1 && $1 ~ /^[0-9]+$/ { print $1 }'); do
    [ -z "$only" ] || [ "$id" = "$only" ] || continue
    parent=$("$tool" config "$id" 2>/dev/null | sed -n 's/^parent: *//p')
    "$tool" listsnapshot "$id" 2>/dev/null | awk -v k="$kind" -v id="$id" -v p="$parent" '
      { l = $0; sub(/^[ \t`|>-]*/, "", l); n = l; sub(/[ \t].*$/, "", n); r = substr(l, length(n) + 1); sub(/^[ \t]*/, "", r)
        if (n == "" || n == "current") next
        t = ""
        if (r ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]/) {
          t = substr(r, 1, 19); r = substr(r, 20); sub(/^[ \t]*/, "", r)
        }
        gsub(/\t/, " ", r)
        printf "row\t%s@%s\t%s/%s\t%s\t%s\t%s\t%s\n", id, n, k, id, n, t, (n == p ? "yes" : ""), r
      }' | while IFS= read -r line; do
        t=$(printf '%s' "$line" | cut -f5)
        if [ -n "$t" ] && z=$(date -d "$t" '+%Y-%m-%d %H:%M:%S%z' 2>/dev/null); then
          printf '%s\n' "$line" | awk -F'\t' -v OFS='\t' -v z="$z" '{ $5 = z; print }'
        else
          printf '%s\n' "$line"
        fi
      done
  done
done
REMOTE
}

# snap_exists NAME -> 0 when the guest has that snapshot
snap_exists() { ssh_run "$TOOL listsnapshot $VMID" | sed 's/^[ `|>-]*//' | awk -v n="$1" '$1 == n { f = 1 } END { exit !f }'; }

# snap_taken NAME -> when it was taken, as listsnapshot says
snap_taken() {
  snap_rows "$VMID" | ssh_script | awk -F'\t' -v id="$VMID@$1" '$1 == "row" && $2 == id && !found++ { print $5 }'
}
