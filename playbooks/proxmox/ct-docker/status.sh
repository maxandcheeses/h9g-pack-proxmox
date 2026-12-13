#!/usr/bin/env bash
# @name: Docker status in a container
# @description: Docker status in a container (read-only)
# @flags: [--vmid ID] [--ssh-key FILE] [--host HOST [--port N] [--user U] | --ssh-alias NAME]
# @asks: vmid
# @guests: ct
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 10
#
# h9g <host> ct-docker status
#
# The container's OS, Docker and Compose versions, whether the
# daemon runs, sshd, its address and LXC features (read-only;
# the default)

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='status'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"

run() {
  ct_state
  step "Docker in $WHAT on ${SSH_DEST}"
  info "status: $CT_STATUS"
  info "unprivileged: $([ "$CT_UNPRIV" = 1 ] && echo yes || echo no)   features: ${CT_FEATURES:-(none)}"
  if [ "$CT_STATUS" != running ]; then info "(start it to look inside: h9g <host> ct/$VMID start)"; return 0; fi
  probe
  info "os: $OS_ID $OS_VERSION"
  info "docker: ${DOCKER:-not installed}"
  info "compose: ${COMPOSE:-not installed}"
  info "daemon: $([ "$SERVICE" = running ] && echo running || echo 'not running')"
  info "sshd: $SSHD"
  info "address: ${ADDRESS:-(none)}"
  report_results
}
run
