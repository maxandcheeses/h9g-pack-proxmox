#!/usr/bin/env bash
# @name: Force stop
# @description: Hard power-off (like pulling the plug); last resort
# @flags: [--kind ct|vm] [--vmid ID] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks:
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 90
#
# Hard power-off, like pulling the plug: a last resort.

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='force-stop'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
power force-stop
