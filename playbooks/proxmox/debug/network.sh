#!/usr/bin/env bash
# @name: Network
# @description: Network: addresses, routes, listening ports
# @flags: [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 60
#
# Network: addresses, routes, listening ports. Read-only.

set -euo pipefail
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
dbg_flags "" "$@"
connect
dbg_network
