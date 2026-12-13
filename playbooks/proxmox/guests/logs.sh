#!/usr/bin/env bash
# @name: Logs
# @description: A container's journal or syslog (read-only)
# @flags: [--kind ct|vm] [--vmid ID] [--lines N] [--follow] [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @asks:
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 30
#
# A container's journal (or syslog): --lines N, --follow until Ctrl-C.
# Read-only.

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='logs'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
guest
[ "$KIND" = ct ] || die "VMs have no log over SSH: h9g <host> $VMID shell (serial console), or ssh into the VM"
[ "$STATUS" = running ] || die "$WHAT isn't running"
src="if command -v journalctl >/dev/null 2>&1; then journalctl --no-pager"
if [ "$FOLLOW" = 1 ]; then
  info "Following; Ctrl-C to stop."
  on_interrupt_return ssh_run "pct exec $VMID -- sh -c '$src -n 20 -f; else tail -n 20 -f /var/log/syslog /var/log/messages 2>/dev/null; fi'" || true
else
  ssh_run "pct exec $VMID -- sh -c '$src -n $LINES; else tail -n $LINES /var/log/syslog /var/log/messages 2>/dev/null; fi'"
fi
