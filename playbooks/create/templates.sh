#!/usr/bin/env bash
# create templates: what a new container can use (read-only).
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
step "What a new container on ${SSH_DEST} can use"
info "next free id: $NEXTID"
info "templates (downloaded):"
if [ ${#TEMPLATES[@]} -eq 0 ]; then info "  (none)"; fi
for t in ${TEMPLATES[@]+"${TEMPLATES[@]}"}; do info "  $t"; done
info "Alpine templates to download (newest first):"
n=0
for t in ${AVAILABLE[@]+"${AVAILABLE[@]}"}; do case "$t" in alpine-*) info "  $t"; n=$((n + 1)) ;; esac; done
[ "$n" -gt 0 ] || info "  (none in the index: h9g <host> -- pveam update)"
info "--template alpine is: ${ALPINE_VOLID:-${ALPINE_NAME:-(none)}}"
info "container storages: ${ROOTDIR[*]:-(none)}"
info "template storages: ${VZTMPL[*]:-(none)}"
info "bridges: ${BRIDGES[*]:-(none)}"
