#!/usr/bin/env bash
# backups create: vzdump --guest to --storage now.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
storage=$H9G_IN_STORAGE mode=${H9G_IN_MODE:-snapshot} compress=${H9G_IN_COMPRESS:-zstd}
backup_load
printf '%s\n' "$BACKUP_STORAGES" | grep -qx -- "$storage" \
  || h9g_refuse "--storage: $storage doesn't hold backups on ${SSH_DEST} (these do: $(printf '%s' "$BACKUP_STORAGES" | tr '\n' ' ' | sed 's/ *$//'))"
cmd="vzdump $VMID --storage $storage --mode $mode --compress $([ "$compress" = none ] && echo 0 || echo "$compress")"
if h9g_planning; then
  echo "Back up $WHAT ($STATUS) to $storage on ${SSH_DEST}, mode $mode$([ "$mode" != stop ] || [ "$STATUS" != running ] || echo ': it is shut down meanwhile, then started again')"
  h9g_plan "$cmd"
  exit 0
fi
step "Backing up $WHAT to $storage"
h9g_progress 1 2 "vzdump $VMID"
ssh_run "$cmd"
h9g_progress 2 2 finished
ok "backed up $WHAT to $storage"
