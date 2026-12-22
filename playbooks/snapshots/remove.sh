#!/usr/bin/env bash
# snapshots remove: the snapshot goes; the guest stays as it is now.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
snap_exists "$SNAP" || h9g_nothing "Nothing to change: $WHAT has no snapshot $SNAP."
h9g_change "Remove the snapshot $SNAP of $WHAT on ${SSH_DEST} (it can't be rolled back to after)" "$TOOL delsnapshot $VMID $SNAP"
ok "removed $SNAP"
