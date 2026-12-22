#!/usr/bin/env bash
# snapshots create: a snapshot of --guest, named --name (or h9g-YYYYMMDD-HHMM).
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
name=${H9G_IN_NAME:-h9g-$(date +%Y%m%d-%H%M)}
desc=${H9G_IN_DESCRIPTION:-}
vmstate=${H9G_IN_VMSTATE:-0}
if [ "$vmstate" = 1 ] && [ "$KIND" != vm ]; then h9g_refuse "--vmstate: only a VM's memory can be kept ($WHAT is a container)"; fi
if [ "$vmstate" = 1 ] && [ "$STATUS" != running ]; then h9g_refuse "--vmstate: $WHAT isn't running, so it has no memory to keep"; fi
! snap_exists "$name" || h9g_refuse "--name: $WHAT already has a snapshot $name"
cmd="$TOOL snapshot $VMID $name${desc:+ --description $(sh_quote "$desc")}$([ "$vmstate" != 1 ] || echo ' --vmstate 1')"
if h9g_planning; then
  echo "Take a snapshot $name of $WHAT ($STATUS) on ${SSH_DEST}"
  h9g_plan "$cmd"
  exit 0
fi
step "Taking a snapshot $name of $WHAT"
ssh_run "$cmd"
h9g_result snapshot "$VMID@$name"
ok "$WHAT has a snapshot $name"
