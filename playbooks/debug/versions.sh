#!/usr/bin/env bash
# debug versions (playbook.json says what it is and takes). Read-only.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
step "Proxmox versions"
ssh_run "pveversion -v"
