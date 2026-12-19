#!/usr/bin/env bash
# guests logs (playbook.json says what it takes): a container's journal or syslog.
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
[ "$KIND" = ct ] || h9g_refuse "VMs have no log over SSH: its shell is the serial console, or ssh into the VM"
[ "$STATUS" = running ] || h9g_refuse "$WHAT isn't running"
lines=${H9G_IN_LINES:-100}
# --since, --timestamps, --previous: the journal's (lib/common.sh's log_journal_args);
# a container with only syslog shows its last lines.
j=$(log_journal_args "${H9G_IN_SINCE:-}" "${H9G_IN_TIMESTAMPS:-0}" "${H9G_IN_PREVIOUS:-0}")
n="-n $lines" n20="-n 20"
if [ -n "${H9G_IN_SINCE:-}" ]; then n="" n20="-n all"; fi
none="else echo \"$WHAT has no journal: --since, --timestamps and --previous need one\" >&2; exit 2; fi"
syslog() { if [ -n "$j" ]; then printf '%s' "$none"; else printf "else tail -n %s %s /var/log/syslog /var/log/messages 2>/dev/null; fi" "$1" "$2"; fi; }
src="if command -v journalctl >/dev/null 2>&1; then journalctl --no-pager"
if [ "${H9G_IN_FOLLOW:-0}" = 1 ] && [ "${H9G_IN_PREVIOUS:-0}" != 1 ]; then   # the boot before is over: nothing to follow
  info "Following; Ctrl-C to stop."
  on_interrupt_return ssh_run "pct exec $VMID -- sh -c '$src $n20 -f $j; $(syslog 20 -f)'" || true
else
  ssh_run "pct exec $VMID -- sh -c '$src $n $j; $(syslog "$lines" "")'"
fi
