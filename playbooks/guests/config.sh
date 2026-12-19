#!/usr/bin/env bash
# guests config (playbook.json says what it takes): pct/qm config as Proxmox
# keeps it, for the live view's y.
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
ssh_run "$TOOL config $VMID"
