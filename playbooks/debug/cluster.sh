#!/usr/bin/env bash
# debug cluster (playbook.json says what it is and takes). Read-only.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
step "Cluster"
ssh_run "pvecm status 2>&1 || true"
step "High availability"
ssh_run "ha-manager status 2>&1 || true"
