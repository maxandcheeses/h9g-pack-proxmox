#!/usr/bin/env bash
# guests shell (playbook.json says what it takes): pct enter (as --user, in
# --shell: pct exec), or a VM's serial console.
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
[ "$STATUS" = running ] || h9g_refuse "$WHAT isn't running"
shell_inputs
if [ "$KIND" = ct ]; then
  sh=${H9G_IN_SHELL:-}
  if [ -n "${H9G_IN_USER:-}" ]; then
    info "${sh:-a login shell} in $WHAT as $H9G_IN_USER (exit or Ctrl-D to come back)"
    with=""
    [ -z "$sh" ] || with=" -s '$sh'"
    ssh_shell "pct exec $VMID -- su -l$with '$H9G_IN_USER'"
  elif [ -n "$sh" ]; then
    info "$sh in $WHAT (exit or Ctrl-D to come back)"; ssh_shell "pct exec $VMID -- '$sh' -l"
  else
    info "entering $WHAT (exit or Ctrl-D to come back)"; ssh_shell "pct enter $VMID"
  fi
else
  [ -z "${H9G_IN_SHELL:-}${H9G_IN_USER:-}" ] || \
    h9g_refuse "$WHAT: a VM's shell here is its serial console (--shell and --user are for containers; o opens it over ssh)"
  info "serial console of $WHAT (Ctrl-O to come back; needs a serial port in the VM)"; ssh_shell "qm terminal $VMID"
fi
