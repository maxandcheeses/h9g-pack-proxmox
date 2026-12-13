#!/usr/bin/env bash
# @name: Cluster
# @description: Cluster quorum and HA state (pvecm, ha-manager)
# @flags: [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 80
#
# Cluster quorum and HA state (pvecm, ha-manager). Read-only.

set -euo pipefail
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
dbg_flags "" "$@"
connect
step "Cluster"
ssh_run "pvecm status 2>&1 || true"
step "High availability"
ssh_run "ha-manager status 2>&1 || true"
