#!/usr/bin/env bash
# @name: Storage
# @description: Storage pools and ZFS health (pvesm, zpool)
# @flags: [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 100
#
# Storage pools and ZFS health (pvesm, zpool). Read-only.

set -euo pipefail
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
dbg_flags "" "$@"
connect
step "Storage"
ssh_run "pvesm status 2>&1"
if dbg_remote_has zpool; then
  step "ZFS pools"
  ssh_run "zpool list 2>&1; echo; zpool status -x 2>&1"
fi
