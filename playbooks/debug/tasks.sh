#!/usr/bin/env bash
# debug tasks (playbook.json says what it is and takes). Read-only.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
step "Recent tasks (last $DBG_LINES)"
ssh_run "pvenode task list --limit $DBG_LINES 2>/dev/null || tail -n $DBG_LINES /var/log/pve/tasks/index"
