#!/usr/bin/env bash
# snapshots rollback: the guest back as it was at this snapshot. A running
# guest is shut down cleanly first (--force: then a hard stop), and started
# again after as --after says.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
snap_exists "$SNAP" || h9g_refuse "$WHAT has no snapshot $SNAP"
after=${H9G_IN_AFTER:-as-before}
cmds=()
if [ "$STATUS" != stopped ]; then cmds+=("$(shutdown_cmd "$(stop_timeout)" "${H9G_IN_FORCE:-0}")"); fi
cmds+=("$TOOL rollback $VMID $SNAP")
case "$after:$STATUS" in
  start:*|as-before:running) cmds+=("$TOOL start $VMID") ;;
esac
taken=$(snap_taken "$SNAP")
if h9g_planning; then
  echo "Roll $WHAT back to its snapshot $SNAP${taken:+ ($taken)} on ${SSH_DEST}: what it changed since then is lost"
  [ "$STATUS" = stopped ] || echo "It is $STATUS: it is shut down first."
  for c in "${cmds[@]}"; do h9g_plan "$c"; done
  exit 0
fi
n=0
for c in "${cmds[@]}"; do
  n=$((n + 1)); h9g_progress "$n" "${#cmds[@]}" "$c"
  ssh_run "$c" || die "stopped at: $c ($WHAT is $(state))"
done
ok "$WHAT is back at $SNAP, and $(state)"
