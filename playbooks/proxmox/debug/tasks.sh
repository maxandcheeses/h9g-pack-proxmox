#!/usr/bin/env bash
# @name: Recent tasks
# @description: Recent Proxmox tasks
# @flags: [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--lines N]
# @asks: lines
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 120
#
# Recent Proxmox tasks. Read-only.

set -euo pipefail
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
dbg_flags "lines" "$@"
connect
n=
dbg_lines n "the task list"
step "Recent tasks (last $n)"
ssh_run "pvenode task list --limit $n 2>/dev/null || tail -n $n /var/log/pve/tasks/index"
