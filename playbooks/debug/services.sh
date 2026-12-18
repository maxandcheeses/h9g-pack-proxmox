#!/usr/bin/env bash
# debug services (playbook.json says what it is and takes). Read-only.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
PVE_SERVICES="pveproxy pvedaemon pvestatd pve-cluster corosync pve-ha-lrm pve-ha-crm pvescheduler"
step "PVE services"
# shellcheck disable=SC2016  # expands on the host
ssh_run 'for s in '"$PVE_SERVICES"'; do printf "%-14s %s\n" "$s" "$(systemctl is-active "$s" 2>/dev/null)"; done'
[ -n "$DBG_UNIT" ] || exit 0
case " $PVE_SERVICES " in *" $DBG_UNIT "*) ;; *) h9g_refuse "--unit $DBG_UNIT isn't a PVE service ($PVE_SERVICES)" ;; esac
step "Journal for $DBG_UNIT (last $DBG_LINES)"
ssh_run "journalctl -u '$DBG_UNIT' --no-pager -n $DBG_LINES"
