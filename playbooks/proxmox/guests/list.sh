#!/usr/bin/env bash
# @name: List guests
# @description: The guests, by VMID (read-only)
# @flags: [--list] [--kind ct|vm] [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @asks:
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 10
#
# The guests, by VMID. Read-only.
#
# --list prints every guest as tab-separated fields (for `h9g <host> guests`):
# kind id status name host cpu% mem maxmem uptime tags, after a
# "#host<TAB>hostname" line.

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='list'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
if [ "$LIST" = 1 ]; then machine_list; exit 0; fi
printf '%-6s %-10s %-9s %s\n' VMID KIND STATUS NAME
kind_guests | while IFS='|' read -r k id st nm; do printf '%-6s %-10s %-9s %s\n' "$id" "$(kind_word "$k")" "$st" "$nm"; done
