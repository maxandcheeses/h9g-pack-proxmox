#!/usr/bin/env bash
# @name: Restart
# @description: Reboot inside the guest (qm/pct reboot)
# @flags: [--kind ct|vm] [--vmid ID] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks:
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 70
#
# Reboot inside the guest (qm/pct reboot).

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='restart'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
power restart
