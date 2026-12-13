#!/usr/bin/env bash
# @name: Start
# @description: Start a stopped guest
# @flags: [--kind ct|vm] [--vmid ID] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks:
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 50
#
# Start a stopped guest.

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='start'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
power start
