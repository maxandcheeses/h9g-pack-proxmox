#!/usr/bin/env bash
# @name: Shut down
# @description: Graceful shutdown (ACPI / init), waiting up to --timeout seconds
# @flags: [--kind ct|vm] [--vmid ID] [--timeout S] [--force] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks:
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 60
#
# Graceful shutdown (ACPI / init), waiting up to --timeout seconds (default
# PVE_SHUTDOWN_TIMEOUT or 180). If it times out it asks whether to force-stop;
# unattended runs only do that with --force.

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='stop'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
power stop
