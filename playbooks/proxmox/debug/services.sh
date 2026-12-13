#!/usr/bin/env bash
# @name: PVE services
# @description: PVE service states, and the journal of one of them
# @flags: [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--unit NAME] [--lines N]
# @asks: unit lines
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 110
#
# PVE service states, and the journal of one of them. Read-only.
#
# --unit names one of them (else it asks; without a terminal: none), --lines
# how many journal lines.

set -euo pipefail
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
dbg_flags "lines unit" "$@"
connect
PVE_SERVICES="pveproxy pvedaemon pvestatd pve-cluster corosync pve-ha-lrm pve-ha-crm pvescheduler"
names=() s='' pick='' n='' known=0
step "PVE services"
# shellcheck disable=SC2016  # expands on the host
ssh_run 'for s in '"$PVE_SERVICES"'; do printf "%-14s %s\n" "$s" "$(systemctl is-active "$s" 2>/dev/null)"; done'
for s in $PVE_SERVICES; do names+=("$s"); done
if [ -n "$DBG_UNIT" ]; then   # --unit answers the question
  for s in "${names[@]}"; do [ "$s" = "$DBG_UNIT" ] && known=1; done
  [ "$known" = 1 ] || die "--unit $DBG_UNIT isn't a PVE service here (${names[*]}); use the logs action for others"
  s=$DBG_UNIT
else
  choose pick "Show the journal of a service?" "no" "${names[@]}"
  [ "$pick" -gt 1 ] || exit 0
  s=${names[$((pick - 2))]}
fi
dbg_lines n "the $s journal"
step "Journal for $s (last $n)"
ssh_run "journalctl -u '$s' --no-pager -n $n"
