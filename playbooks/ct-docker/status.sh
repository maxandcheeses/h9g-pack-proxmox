#!/usr/bin/env bash
# ct-docker status: Docker in the container (read-only).
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
ct_state
step "Docker in $WHAT on ${SSH_DEST}"
info "status: $CT_STATUS"
info "unprivileged: $([ "$CT_UNPRIV" = 1 ] && echo yes || echo no)   features: ${CT_FEATURES:-(none)}"
if [ "$CT_STATUS" != running ]; then
  info "(start it to look inside: h9g <host> ct/$VMID start)"
  report_results; exit 0
fi
probe
info "os: $OS_ID $OS_VERSION"
info "docker: ${DOCKER:-not installed}"
info "compose: ${COMPOSE:-not installed}"
info "daemon: $([ "$SERVICE" = running ] && echo running || echo 'not running')"
info "sshd: $SSHD"
info "address: ${ADDRESS:-(none)}"
report_results
