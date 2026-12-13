#!/usr/bin/env bash
# @name: Shell
# @description: A shell in a container (pct enter), a VM's serial console
# @flags: [--kind ct|vm] [--vmid ID] [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @asks:
# @terminal: true
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 40
# @interrupt: passthrough
#
# A shell in a container (pct enter), or a VM's serial console (needs a
# serial port in the VM). Needs a terminal.

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='shell'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
guest
[ "$STATUS" = running ] || die "$WHAT isn't running"
if [ "$KIND" = ct ]; then
  info "entering $WHAT (exit or Ctrl-D to come back)"; ssh_shell "pct enter $VMID"
else
  info "serial console of $WHAT (Ctrl-O to come back; needs a serial port in the VM)"; ssh_shell "qm terminal $VMID"
fi
