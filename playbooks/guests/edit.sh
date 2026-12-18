#!/usr/bin/env bash
# guests edit (playbook.json says what it takes; docs/STANDARD.md §7.8):
# pct/qm set and resize. Changes Proxmox keeps pending until a restart apply
# now only with --then-restart (a clean shutdown, then start).
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
pve_fetch
edit3_want hostname name sockets cores cpu cpulimit memory swap balloon onboot startup notes protection \
  features boot agent ciuser tag net mp ipconfig resize
[ "${H9G_IN_DROP:-0}" != 1 ] || PVE_ARGS+=(--drop)
if h9g_planning && [ "${H9G_IN_THEN_RESTART:-0}" = 1 ] && [ "$STATUS" = running ]; then
  echo "Then, if Proxmox keeps changes pending: $(shutdown_cmd "$(stop_timeout)" 0) && $TOOL start $VMID"
fi
edit3_apply "$KIND" "Edit $WHAT on ${SSH_DEST}" "${PVE_ARGS[@]}"
ok "$WHAT edited"
if [ "$EDIT_PENDING" = 1 ] && [ "$(state)" = running ]; then
  if [ "${H9G_IN_THEN_RESTART:-0}" = 1 ]; then
    step "Shut $WHAT down and start it again, so they apply"
    ssh_run "$(shutdown_cmd "$(stop_timeout)" 0)" || die "$WHAT didn't shut down: the changes apply when it next starts"
    ssh_run "$TOOL start $VMID"
    ok "$WHAT started again"
  else
    info "They apply when $WHAT next starts (shut down and start it, or --then-restart)."
  fi
fi
