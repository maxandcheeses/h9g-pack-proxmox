#!/usr/bin/env bash
# @name: Proxmox debugging
# @description: Read-only checks on a Proxmox VE host: logs, dmesg, cluster, guests, storage, services
# @kind: debug
# @flags: [--action ID] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--lines N] [--unit NAME] [--mode errors|unit|recent|follow] [--follow] [--dmesg errors|all]
# @asks: logs=mode unit lines; dmesg=dmesg; services=unit lines
# @tags: proxmox, pve, debug, logs, journalctl, dmesg, cluster, zfs, qm, pct
#
# Every action only reads: nothing is restarted or changed. It asks which
# host to use (configured PVE_HOST, a host/IP, or an ssh config alias) and
# which check to run; flags answer those questions for unattended use
# (without a terminal it runs "overview").
#
# Actions:
#   overview   host, OS, uptime, memory, disks, failed service count
#   dmesg      kernel messages (errors/warnings or all)
#   logs       system journal: errors, one service, recent, or follow live
#   failed     failed systemd services
#   top        top processes by CPU and memory
#   network    addresses, routes, listening ports
#   versions   pveversion -v
#   cluster    cluster quorum and HA state (pvecm, ha-manager)
#   guests     VMs and containers (qm list, pct list)
#   storage    storage pools and ZFS health (pvesm, zpool)
#   services   PVE service states, and the journal of one of them
#   tasks      recent Proxmox tasks
#
# Adding an action: write action_<id>() and add "<id>|<label>" to ACTIONS.

set -euo pipefail
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../.." && pwd)/lib}
# shellcheck source=../../lib/common.sh
source "$LIB/common.sh"
# shellcheck source=../../lib/debug.sh
source "$LIB/debug.sh"

# shellcheck disable=SC2034  # read by action_menu (lib/common.sh)
ACTIONS=(
  "overview|Overview: uptime, memory, disks"
  "dmesg|Kernel messages (dmesg)"
  "logs|System journal (journalctl)"
  "failed|Failed services"
  "top|Top processes"
  "network|Network: addresses, routes, ports"
  "versions|Proxmox versions"
  "cluster|Cluster and HA state"
  "guests|VMs and containers"
  "storage|Storage and ZFS health"
  "services|PVE services and their logs"
  "tasks|Recent Proxmox tasks"
)
PVE_SERVICES="pveproxy pvedaemon pvestatd pve-cluster corosync pve-ha-lrm pve-ha-crm pvescheduler"

ACTION=''
# shellcheck disable=SC2034  # TARGET_* are read by choose_ssh_target, DBG_* by lib/debug.sh
while [ $# -gt 0 ]; do
  case "$1" in
    --action) need_value "$@"; shift; ACTION=$1 ;;
    --host) need_value "$@"; shift; TARGET_HOST=$1 ;;
    --port) need_value "$@"; shift; TARGET_PORT=$1 ;;
    --user) need_value "$@"; shift; TARGET_USER=$1 ;;
    --ssh-alias) need_value "$@"; shift; TARGET_ALIAS=$1 ;;
    --lines) need_value "$@"; shift; DBG_LINES=$1 ;;
    --unit) need_value "$@"; shift; DBG_UNIT=$1 ;;
    --mode) need_value "$@"; shift; DBG_LOG_MODE=$1 ;;
    --follow|-f) DBG_LOG_MODE=follow ;;
    --dmesg) need_value "$@"; shift; DBG_DMESG=$1 ;;
    -h|--help) show_help "$0"; exit 0 ;;
    *) usage_error "unknown argument: $1 (try --help)" ;;
  esac
  shift
done
require_cmd ssh
action_check "$ACTION"
dbg_check_flags

action_overview() { dbg_overview; }
action_dmesg()    { dbg_dmesg; }
action_logs()     { dbg_logs; }
action_failed()   { dbg_failed; }
action_top()      { dbg_top; }
action_network()  { dbg_network; }

action_versions() {
  step "Proxmox versions"
  ssh_run "pveversion -v"
}

action_cluster() {
  step "Cluster"
  ssh_run "pvecm status 2>&1 || true"
  step "High availability"
  ssh_run "ha-manager status 2>&1 || true"
}

action_guests() {
  step "Virtual machines"
  ssh_run "qm list 2>&1"
  step "Containers"
  ssh_run "pct list 2>&1"
}

action_storage() {
  step "Storage"
  ssh_run "pvesm status 2>&1"
  if dbg_remote_has zpool; then
    step "ZFS pools"
    ssh_run "zpool list 2>&1; echo; zpool status -x 2>&1"
  fi
}

action_services() {
  local names=() s pick n known
  step "PVE services"
  # shellcheck disable=SC2016  # expands on the host
  ssh_run 'for s in '"$PVE_SERVICES"'; do printf "%-14s %s\n" "$s" "$(systemctl is-active "$s" 2>/dev/null)"; done'
  for s in $PVE_SERVICES; do names+=("$s"); done
  if [ -n "$DBG_UNIT" ]; then   # --unit answers the question
    known=0
    for s in "${names[@]}"; do [ "$s" = "$DBG_UNIT" ] && known=1; done
    [ "$known" = 1 ] || die "--unit $DBG_UNIT isn't a PVE service here (${names[*]}); use the logs action for others"
    s=$DBG_UNIT
  else
    choose pick "Show the journal of a service?" "no" "${names[@]}"
    [ "$pick" -gt 1 ] || return 0
    s=${names[$((pick - 2))]}
  fi
  dbg_lines n "the $s journal"
  step "Journal for $s (last $n)"
  ssh_run "journalctl -u '$s' --no-pager -n $n"
}

action_tasks() {
  local n
  dbg_lines n "the task list"
  step "Recent tasks (last $n)"
  ssh_run "pvenode task list --limit $n 2>/dev/null || tail -n $n /var/log/pve/tasks/index"
}

choose_ssh_target "Proxmox host" "${PVE_HOST:-}" "${PVE_SSH_PORT:-22}" "${PVE_SSH_USER:-root}"
info "using ${SSH_DEST}${SSH_PORT:+ port $SSH_PORT}"
ssh_run true 2>/dev/null || die "can't SSH to ${SSH_DEST}${SSH_PORT:+:$SSH_PORT} (host down, wrong port, or key not authorized)"
ssh_run 'command -v pveversion >/dev/null' 2>/dev/null || warn "${SSH_DEST} doesn't look like a Proxmox host (no pveversion); the generic actions still work"
action_menu "$ACTION" overview
