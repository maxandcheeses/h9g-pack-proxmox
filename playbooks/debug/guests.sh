#!/usr/bin/env bash
# debug guests (playbook.json says what it is and takes). Read-only.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
step "Virtual machines"
ssh_run "qm list 2>&1"
step "Containers"
ssh_run "pct list 2>&1"
