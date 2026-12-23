# shellcheck shell=bash
# shellcheck disable=SC2034  # read by the actions
# What the backups actions share (docs/STANDARD.md §7.4): the pack's
# lib/pve.sh (the connection; create's guest, from --guest, as VMID, KIND,
# TOOL, WHAT), and the archives. A backup row's id is its volume id
# (STORAGE:backup/vzdump-lxc-105-2026_12_20-14_00_00.tar.zst, or a Proxmox
# Backup Server's STORAGE:backup/ct/105/2026-12-20T14:00:00Z).
if [ -n "${H9G_IN_GUEST:-}" ]; then H9G_TARGET=$H9G_IN_GUEST; else PVE_ON=list; fi
unset H9G_ROW_KIND
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"

# backup_rows -> the remote sh script printing a `row` line per archive:
# ID GUEST STORAGE TAKEN SIZE FORMAT, and a `storage NAME` line per backup storage.
backup_rows() {
  cat <<'REMOTE'
for s in $(pvesm status --content backup 2>/dev/null | awk 'NR > 1 && $3 == "active" { print $1 }'); do
  printf 'storage\t%s\n' "$s"
  pvesm list "$s" --content backup 2>/dev/null | awk -v s="$s" '
    NR > 1 && $1 ~ /:/ {
      v = $1; g = ""; t = ""
      if (match(v, /vzdump-(lxc|qemu)-[0-9]+-/)) {
        p = substr(v, RSTART, RLENGTH); k = (p ~ /lxc/ ? "ct" : "vm"); gsub(/[^0-9]/, "", p); g = k "/" p
        r = substr(v, RSTART + RLENGTH, 19)
        if (r ~ /^[0-9][0-9][0-9][0-9]_[0-9][0-9]_[0-9][0-9]-[0-9][0-9]_[0-9][0-9]_[0-9][0-9]$/)
          t = substr(r, 1, 4) "-" substr(r, 6, 2) "-" substr(r, 9, 2) " " substr(r, 12, 2) ":" substr(r, 15, 2) ":" substr(r, 18, 2)
      } else if (match(v, /backup\/(ct|vm)\/[0-9]+\//)) {
        p = substr(v, RSTART + 7, RLENGTH - 8); g = p; t = substr(v, RSTART + RLENGTH)
      }
      printf "row\t%s\t%s\t%s\t%s\t%s\t%s\n", v, g, s, t, $4, $2
    }'
done | while IFS= read -r line; do
  case "$line" in row*) ;; *) printf '%s\n' "$line"; continue ;; esac
  t=$(printf '%s' "$line" | cut -f5)
  case "$t" in *T*|'') printf '%s\n' "$line"; continue ;; esac
  if z=$(date -d "$t" '+%Y-%m-%d %H:%M:%S%z' 2>/dev/null); then
    printf '%s\n' "$line" | awk -F'\t' -v OFS='\t' -v z="$z" '{ $5 = z; print }'
  else
    printf '%s\n' "$line"
  fi
done
REMOTE
}

# human BYTES -> 1.2 GiB
human() { awk -v n="$1" 'BEGIN { split("B KiB MiB GiB TiB", u); i = 1; while (n >= 1024 && i < 5) { n /= 1024; i++ }
  if (i == 1) printf "%d B", n; else printf "%.1f %s", n, u[i] }'; }

# BACKUP_STORAGES (newline-separated) and BACKUP_ROWS: what is there now.
backup_load() {
  local out
  out=$(backup_rows | ssh_script) || die "can't list the backups on ${SSH_DEST}"
  BACKUP_STORAGES=$(printf '%s\n' "$out" | awk -F'\t' '$1 == "storage" { print $2 }')
  BACKUP_ROWS=$(printf '%s\n' "$out" | awk -F'\t' -v OFS='\t' '$1 == "row"')
}

# the_backup -> VOLID, B_GUEST (ct/105), B_KIND, B_VMID, B_SIZE of the row (H9G_TARGET), which must be there.
the_backup() {
  VOLID=${H9G_TARGET:-}
  case "$VOLID" in
    -*|*..*|'') h9g_refuse "not a backup: ${VOLID:-none given} (run it on a row)" ;;
  esac
  [[ "$VOLID" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*:[A-Za-z0-9_./:+-]+$ ]] || h9g_refuse "not a backup volume id: $VOLID"
  backup_load
  local row
  row=$(printf '%s\n' "$BACKUP_ROWS" | awk -F'\t' -v v="$VOLID" '$2 == v && !found++ { print }')
  [ -n "$row" ] || h9g_refuse "no backup $VOLID on ${SSH_DEST}"
  B_GUEST=$(printf '%s' "$row" | cut -f3)
  B_SIZE=$(printf '%s' "$row" | cut -f6)
  B_TAKEN=$(printf '%s' "$row" | cut -f5)
  B_KIND=${B_GUEST%%/*} B_VMID=${B_GUEST#*/}
}
