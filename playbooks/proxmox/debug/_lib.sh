# shellcheck shell=bash
# The Proxmox debug actions' shared start: lib/, and how they connect.
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../../.." && pwd)/lib}
# shellcheck source=../../../lib/common.sh
source "$LIB/common.sh"
# shellcheck source=../../../lib/debug.sh
source "$LIB/debug.sh"

# connect -> the target (asked, or from the flags), checked with ssh.
connect() {
  dbg_connect "Proxmox host" "${PVE_HOST:-}" "${PVE_SSH_PORT:-22}" "${PVE_SSH_USER:-root}"
  ssh_run 'command -v pveversion >/dev/null' 2>/dev/null \
    || warn "${SSH_DEST} doesn't look like a Proxmox host (no pveversion); the generic actions still work"
}
