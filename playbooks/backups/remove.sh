#!/usr/bin/env bash
# backups remove: the archive is deleted (pvesm free).
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
the_backup
h9g_change "Delete the backup $VOLID of $B_GUEST ($(human "${B_SIZE:-0}")${B_TAKEN:+, $B_TAKEN}) on ${SSH_DEST}: it can't be restored after" \
  "pvesm free $VOLID"
ok "deleted $VOLID"
