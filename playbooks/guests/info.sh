#!/usr/bin/env bash
# guests info (playbook.json says what it takes): its config and the changes
# Proxmox keeps pending until it restarts.
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
echo "$WHAT on ${SSH_DEST} is $STATUS"
step "Config"
ssh_run "$TOOL config $VMID" | config_shown
step "Pending changes (applied when it restarts)"
ssh_run "$TOOL pending $VMID 2>/dev/null | grep -E '^(new|del)' || echo '(none)'"
