# shellcheck shell=bash
# shellcheck disable=SC2034  # DBG_* are read by lib/debug.sh
# What the Proxmox host debug actions share: lib/, their inputs as lib/debug.sh's
# DBG_* values, and the connection. Every action only reads: nothing
# restarts, writes, or wakes sleeping disks.
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../../.." && pwd)/lib}
# shellcheck source=/dev/null
source "$LIB/common.sh"
# shellcheck source=/dev/null
source "$LIB/debug.sh"
# shellcheck source=/dev/null
source "$LIB/h9g.sh"

DBG_LINES=${H9G_IN_LINES:-50}
DBG_UNIT=${H9G_IN_UNIT:-}
DBG_LOG_MODE=${H9G_IN_MODE:-}
DBG_DMESG=${H9G_IN_DMESG:-}
DBG_SINCE=${H9G_IN_SINCE:-}
DBG_TIMESTAMPS=${H9G_IN_TIMESTAMPS:-0}
DBG_PREVIOUS=${H9G_IN_PREVIOUS:-0}
if [ "${H9G_VIA:-ssh}" = api ]; then              # over the host's API (STANDARD.md §16): no ssh
  # shellcheck source=../../lib/pveapi.sh
  source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../lib/pveapi.sh"
  return 0
fi
dbg_connect "Proxmox host" "${PVE_HOST:-}" "${PVE_SSH_PORT:-22}" "${PVE_SSH_USER:-root}"
ssh_run 'command -v pveversion >/dev/null' 2>/dev/null \
  || warn "${SSH_DEST} doesn't look like a Proxmox host (no pveversion); the generic actions still work"
