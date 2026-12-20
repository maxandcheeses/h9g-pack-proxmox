#!/usr/bin/env bash
# guests attach (playbook.json says what it takes): a container's console
# (pct console) or a VM's serial console (qm terminal).
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
[ "$STATUS" = running ] || h9g_refuse "$WHAT isn't running"
if [ "$KIND" = ct ]; then
  info "console of $WHAT: Ctrl-A Q detaches"; ssh_shell "pct console $VMID"
else
  info "serial console of $WHAT: Ctrl-O detaches (needs a serial port in the VM)"; ssh_shell "qm terminal $VMID"
fi
