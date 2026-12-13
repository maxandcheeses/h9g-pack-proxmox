#!/usr/bin/env bash
# @name: Proxmox versions
# @description: Proxmox versions (pveversion -v)
# @flags: [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 70
#
# Proxmox versions (pveversion -v). Read-only.

set -euo pipefail
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
dbg_flags "" "$@"
connect
step "Proxmox versions"
ssh_run "pveversion -v"
