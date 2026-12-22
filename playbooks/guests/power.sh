#!/usr/bin/env bash
# guests start|shutdown|stop|reboot|reset (playbook.json says what each
# takes): the guest verbs (docs/STANDARD.md §7.1), each only where it fits
# the guest's state (start a stopped one; stop or restart a running one).
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
verb=${H9G_ACTION##*/}   # the action's id: proxmox:guests/start
case "$verb" in
  start) [ "$STATUS" = stopped ] || h9g_nothing "Nothing to change: $WHAT is already $STATUS." ;;
  shutdown|stop) [ "$STATUS" != stopped ] || h9g_nothing "Nothing to change: $WHAT is already stopped." ;;
  *) [ "$STATUS" != stopped ] || h9g_refuse "can't $verb $WHAT: it is stopped (start it)" ;;
esac
t=$(stop_timeout)
if [ "${H9G_VIA:-ssh}" = api ]; then              # Proxmox's API: each call starts a task, waited for
  base="POST $PVE_API/nodes/$NODE/$TYPE/$VMID/status"
  force=${H9G_IN_FORCE:-0}
  calls=()
  case "$verb" in
    start)    desc="Start $WHAT"; calls=("$base/start") ;;
    shutdown) desc="Shut down $WHAT (waiting up to ${t}s$([ "$force" != 1 ] || echo ', then a hard stop'))"
              calls=("$base/shutdown {\"timeout\": $t$([ "$force" != 1 ] || echo ', "forceStop": 1')}") ;;
    stop)     desc="Stop $WHAT now (hard stop)"; calls=("$base/stop") ;;
    reboot)
      if [ "$force" = 1 ]; then
        desc="Restart $WHAT: a clean shutdown (a hard stop after ${t}s), then start"
        calls=("$base/shutdown {\"timeout\": $t, \"forceStop\": 1}" "$base/start")
      else
        desc="Restart $WHAT (reboot)"; calls=("$base/reboot")
      fi ;;
    reset)    desc="Reset $WHAT: a hard stop, then start"; calls=("$base/stop" "$base/start") ;;
    *) h9g_refuse "not a guest verb: $verb" ;;
  esac
  if h9g_planning; then
    echo "$desc on node $NODE, over ${SSH_DEST}"
    for c in "${calls[@]}"; do h9g_plan "$c"; done
    exit 0
  fi
  step "$desc on node $NODE"
  for c in "${calls[@]}"; do
    PVE_TASK_WAIT=$((t + 60)) pve_api_do "$c" || die "$WHAT is still $(state)"
  done
  ok "$WHAT is now $(state)"
  exit 0
fi
case "$verb" in
  start)    desc="Start $WHAT"; cmd="$TOOL start $VMID" ;;
  shutdown)
    desc="Shut down $WHAT (waiting up to ${t}s$([ "${H9G_IN_FORCE:-0}" != 1 ] || echo ', then a hard stop'))"
    cmd=$(shutdown_cmd "$t" "${H9G_IN_FORCE:-0}") ;;
  stop)     desc="Stop $WHAT now (hard stop)"; cmd="$TOOL stop $VMID" ;;
  reboot)
    if [ "${H9G_IN_FORCE:-0}" = 1 ]; then
      desc="Restart $WHAT: a clean shutdown (a hard stop after ${t}s), then start"; cmd="$(shutdown_cmd "$t" 1) && $TOOL start $VMID"
    else
      desc="Restart $WHAT ($TOOL reboot)"; cmd="$TOOL reboot $VMID"
    fi ;;
  reset)    desc="Reset $WHAT: a hard stop, then start"; cmd="$TOOL stop $VMID && $TOOL start $VMID" ;;
  *) h9g_refuse "not a guest verb: $verb" ;;
esac
h9g_change "$desc on ${SSH_DEST}" "$cmd" || die "$WHAT is still $(state)"
ok "$WHAT is now $(state)"
