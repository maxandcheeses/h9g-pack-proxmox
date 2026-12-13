#!/usr/bin/env bash
# @name: Stop, then start
# @description: Graceful shutdown, then start: applies pending config changes
# @flags: [--kind ct|vm] [--vmid ID] [--timeout S] [--force] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks:
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 80
#
# Graceful shutdown, then start: a full power cycle that applies pending
# config changes, unlike restart. --timeout and --force as for stop.

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='stop-start'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
power stop-start
