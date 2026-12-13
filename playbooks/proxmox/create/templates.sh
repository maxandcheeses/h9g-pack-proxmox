#!/usr/bin/env bash
# @name: What a new container can use
# @description: What a new container can use (read-only)
# @flags: [--list] [--template TEMPLATE] [--vmid ID] [--hostname NAME] [--storage STORAGE] [--disk GB] [--cores N] [--memory MIB] [--swap MIB] [--bridge BRIDGE] [--vlan TAG] [--ip ADDRESS] [--gateway IP] [--unprivileged yes|no] [--features SPEC] [--onboot yes|no] [--start yes|no] [--template-storage STORAGE] [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @asks:
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 10
#
# h9g <host> create templates
#
# What a new container can use: the next free id, downloaded
# templates, Alpine templates to download, storages, bridges
# (read-only; the default)

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='templates'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"

run() {
  step "What a new container on ${SSH_DEST} can use"
  info "next free id: $NEXTID"
  info "templates (downloaded):"
  if [ ${#TEMPLATES[@]} -eq 0 ]; then info "  (none)"; fi
  for t in ${TEMPLATES[@]+"${TEMPLATES[@]}"}; do info "  $t"; done
  info "Alpine templates to download (newest first):"
  local n=0
  for t in ${AVAILABLE[@]+"${AVAILABLE[@]}"}; do case "$t" in alpine-*) info "  $t"; n=$((n + 1)) ;; esac; done
  [ "$n" -gt 0 ] || info "  (none in the index: h9g <host> -- pveam update)"
  info "--template alpine is: ${ALPINE_VOLID:-${ALPINE_NAME:-(none)}}"
  info "container storages: ${ROOTDIR[*]:-(none)}"
  info "template storages: ${VZTMPL[*]:-(none)}"
  info "bridges: ${BRIDGES[*]:-(none)}"
}
run
