#!/usr/bin/env bash
# debug storage (playbook.json says what it is and takes). Read-only.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
step "Storage"
ssh_run "pvesm status 2>&1"
if dbg_remote_has zpool; then
  step "ZFS pools"
  ssh_run "zpool list 2>&1; echo; zpool status -x 2>&1"
fi
