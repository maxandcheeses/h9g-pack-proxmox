#!/usr/bin/env bash
# debug dmesg (playbook.json says what it is and takes). Read-only.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
dbg_dmesg
