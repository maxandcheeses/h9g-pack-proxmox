#!/usr/bin/env bash
# guests shell (playbook.json says what it takes): pct enter, or a VM's serial console.
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
[ "$STATUS" = running ] || h9g_refuse "$WHAT isn't running"
if [ "$KIND" = ct ]; then
  info "entering $WHAT (exit or Ctrl-D to come back)"; ssh_shell "pct enter $VMID"
else
  info "serial console of $WHAT (Ctrl-O to come back; needs a serial port in the VM)"; ssh_shell "qm terminal $VMID"
fi
