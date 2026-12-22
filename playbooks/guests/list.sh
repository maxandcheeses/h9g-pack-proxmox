#!/usr/bin/env bash
# guests list (playbook.json says what it takes): the guest rows, and the
# host's own name (a kv line) so a cluster's table shows this host's guests.
set -euo pipefail
# shellcheck disable=SC2034  # read by lib/pve.sh
PVE_ON=list
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
if [ "${H9G_VIA:-ssh}" = api ]; then            # the cluster's guests, from its API (STANDARD.md §16)
  node=$(pve_node) || die "can't ask ${SSH_DEST} which node it is"
  rows=$(pve_api_rows) || die "can't list the guests from ${SSH_DEST}"
  h9g_kv host "$node"
  [ -z "$rows" ] || printf '%s\n' "$rows" | awk -F'\t' -v OFS='\t' '{ print "::h9g row", $0 }'
  exit 0
fi
pve_list_script | ssh_script | awk -F'\t' -v OFS='\t' '
  $1 == "host" { print "::h9g kv", "host", $2; next }
  $1 == "row" { $1 = "::h9g row"; print }'
