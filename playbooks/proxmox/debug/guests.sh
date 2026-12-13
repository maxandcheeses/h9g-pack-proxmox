#!/usr/bin/env bash
# @name: Guests
# @description: VMs and containers (qm list, pct list)
# @flags: [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 90
#
# VMs and containers (qm list, pct list). Read-only.

set -euo pipefail
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
dbg_flags "" "$@"
connect
step "Virtual machines"
ssh_run "qm list 2>&1"
step "Containers"
ssh_run "pct list 2>&1"
