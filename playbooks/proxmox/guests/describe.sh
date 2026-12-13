#!/usr/bin/env bash
# @name: Describe
# @description: The guest's config and pending changes (read-only)
# @flags: [--kind ct|vm] [--vmid ID] [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @asks:
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 20
#
# Show the guest's config and the changes Proxmox keeps pending until it
# restarts. Read-only.

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='describe'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
guest
do_action describe
