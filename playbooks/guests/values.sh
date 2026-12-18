#!/usr/bin/env bash
# guests values (playbook.json says what it takes): what edit starts from.
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
pve_fetch
edit3_values "$KIND" "${PVE_ARGS[@]}"
