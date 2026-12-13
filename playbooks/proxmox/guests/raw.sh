#!/usr/bin/env bash
# @name: Raw config
# @description: Its config file in $EDITOR (checked, diffed and confirmed)
# @flags: [--kind ct|vm] [--vmid ID] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks:
# @terminal: true
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 120
#
# Its config file in $EDITOR: checked, diffed and confirmed; the old one is
# kept in ~/.homelab on the host. Needs a terminal.

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='raw'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
guest
pve_raw
