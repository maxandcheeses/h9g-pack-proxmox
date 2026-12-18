#!/usr/bin/env bash
# guests logs (playbook.json says what it takes): a container's journal or syslog.
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
[ "$KIND" = ct ] || h9g_refuse "VMs have no log over SSH: its shell is the serial console, or ssh into the VM"
[ "$STATUS" = running ] || h9g_refuse "$WHAT isn't running"
lines=${H9G_IN_LINES:-100}
src="if command -v journalctl >/dev/null 2>&1; then journalctl --no-pager"
if [ "${H9G_IN_FOLLOW:-0}" = 1 ]; then
  info "Following; Ctrl-C to stop."
  on_interrupt_return ssh_run "pct exec $VMID -- sh -c '$src -n 20 -f; else tail -n 20 -f /var/log/syslog /var/log/messages 2>/dev/null; fi'" || true
else
  ssh_run "pct exec $VMID -- sh -c '$src -n $lines; else tail -n $lines /var/log/syslog /var/log/messages 2>/dev/null; fi'"
fi
