#!/usr/bin/env bash
# snapshots list: every snapshot of this host's containers and VMs, a row each.
set -euo pipefail
# shellcheck disable=SC2034  # read by lib/pve.sh
PVE_ON=list
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
snap_rows "" | ssh_script | awk -F'\t' -v OFS='\t' '$1 == "row" { $1 = "::h9g row"; print }'
