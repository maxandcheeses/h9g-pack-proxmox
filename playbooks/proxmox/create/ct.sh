#!/usr/bin/env bash
# @name: Create a container
# @description: Create a container
# @flags: [--template TEMPLATE] [--vmid ID] [--hostname NAME] [--storage STORAGE] [--disk GB] [--cores N] [--memory MIB] [--swap MIB] [--bridge BRIDGE] [--vlan TAG] [--ip ADDRESS] [--gateway IP] [--unprivileged yes|no] [--features SPEC] [--onboot yes|no] [--start yes|no] [--template-storage STORAGE] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks: template vmid:new hostname:new storage disk cores memory swap bridge vlan ip gateway unprivileged features onboot start template-storage
# @results: vmid, guest, hostname, address
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER PVE_CT_BRIDGE PVE_CT_CORES PVE_CT_DISK PVE_CT_MEMORY PVE_CT_STORAGE PVE_CT_SWAP PVE_CT_TEMPLATE PVE_CT_TEMPLATE_STORAGE PVE_CT_VLAN
# @mounts: ssh
# @order: 20
#
# h9g <host> create ct
#
# Create a container: shows the exact pveam/pct commands, then
# asks before running them
#
# It shows the exact commands and asks first; --yes skips that (unattended runs need it).

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='ct'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"

run() {
  local tpl vmid host storage tstore='' disk cores memory swap bridge vlan ip gateway unpriv features onboot start
  local opts=() t def

  # Template.
  tpl=${F_TEMPLATE:-$(pve_setting CT_TEMPLATE alpine)}
  if [ -z "$F_TEMPLATE" ] && is_interactive; then
    opts=()
    [ -z "$ALPINE_NAME$ALPINE_VOLID" ] || opts+=(alpine)
    for t in ${TEMPLATES[@]+"${TEMPLATES[@]}"} ${AVAILABLE[@]+"${AVAILABLE[@]}"}; do opts+=("$t"); done
    [ ${#opts[@]} -gt 0 ] || no_alpine
    in_list "$tpl" "${opts[@]}" || tpl=${opts[0]}
    info "(alpine is the newest Alpine: ${ALPINE_VOLID:-$ALPINE_NAME})"
    pick tpl "Which template?" "$tpl" "${opts[@]}"
  fi
  check_field template "$tpl" || exit 2
  if ! resolve_template "$tpl"; then
    [ "$tpl" != alpine ] || no_alpine
    usage_error "--template: '$tpl' isn't on ${SSH_DEST} or in its index (see: h9g <host> create templates)"
  fi

  # Id and name.
  field vmid vmid "Container id" "$NEXTID" "$(given "$F_VMID")" "$F_VMID"
  case "$USED" in *" $vmid "*) usage_error "--vmid: $vmid is in use on ${SSH_DEST} (the next free one is $NEXTID)" ;; esac
  case "${TPL_VOLID:-$TPL_NAME}" in *alpine-*) def=alpine-$vmid ;; *) def=ct-$vmid ;; esac
  field host hostname "Hostname" "$def" "$(given "$F_HOSTNAME")" "$F_HOSTNAME"

  # Storage.
  [ ${#ROOTDIR[@]} -gt 0 ] || die "no active storage for containers on ${SSH_DEST} (pvesm status --content rootdir)"
  storage=${F_STORAGE:-$(pve_setting CT_STORAGE '')}
  if [ -z "$storage" ] || ! in_list "$storage" "${ROOTDIR[@]}"; then
    if [ -n "$F_STORAGE" ]; then usage_error "--storage: '$F_STORAGE' isn't a container storage on ${SSH_DEST} (${ROOTDIR[*]})"; fi
    storage=${ROOTDIR[0]}
    for t in local-lvm local-zfs; do in_list "$t" "${ROOTDIR[@]}" && { storage=$t; break; }; done
  fi
  [ -n "$F_STORAGE" ] || pick storage "Root disk storage?" "$storage" "${ROOTDIR[@]}"
  field disk disk "Root disk size (GB)" "$(pve_setting CT_DISK 4)" "$(given "$F_DISK")" "$F_DISK"

  # Resources.
  field cores cores "CPU cores" "$(pve_setting CT_CORES 1)" "$(given "$F_CORES")" "$F_CORES"
  field memory memory "Memory (MiB)" "$(pve_setting CT_MEMORY 512)" "$(given "$F_MEMORY")" "$F_MEMORY"
  field swap swap "Swap (MiB)" "$(pve_setting CT_SWAP 512)" "$(given "$F_SWAP")" "$F_SWAP"

  # Network.
  [ ${#BRIDGES[@]} -gt 0 ] || die "no network bridge on ${SSH_DEST} (ip link show type bridge)"
  bridge=${F_BRIDGE:-$(pve_setting CT_BRIDGE vmbr0)}
  if ! in_list "$bridge" "${BRIDGES[@]}"; then
    if [ -n "$F_BRIDGE" ]; then usage_error "--bridge: '$F_BRIDGE' isn't a bridge on ${SSH_DEST} (${BRIDGES[*]})"; fi
    bridge=${BRIDGES[0]}
  fi
  [ -n "$F_BRIDGE" ] || pick bridge "Network bridge?" "$bridge" "${BRIDGES[@]}"
  field vlan vlan "VLAN tag (empty for none)" "$(pve_setting CT_VLAN '')" "$G_VLAN" "$F_VLAN"
  field ip ip "IPv4 address (dhcp, or 198.51.100.50/24)" dhcp "$(given "$F_IP")" "$F_IP"
  gateway=''
  if [ "$ip" != dhcp ]; then
    field gateway gateway "Gateway (empty for none)" "" "$G_GATEWAY" "$F_GATEWAY"
  elif [ -n "$F_GATEWAY" ]; then
    usage_error "--gateway goes with a static --ip, not dhcp"
  fi

  # Options.
  unpriv=${F_UNPRIV:-yes}; [ -n "$F_UNPRIV" ] || pick unpriv "Unprivileged container?" yes yes no
  if [ "$G_FEATURES" = 1 ]; then features=$F_FEATURES
  else
    if [ "$unpriv" = yes ]; then def=nesting=1; else def=''; fi
    field features features "Features (empty for none)" "$def" 0
  fi
  onboot=${F_ONBOOT:-no}; [ -n "$F_ONBOOT" ] || pick onboot "Start with the host (onboot)?" no yes no
  start=${F_START:-yes}; [ -n "$F_START" ] || pick start "Start it once created?" yes yes no

  # Where a template is downloaded to (only when one is).
  if [ -n "$TPL_NAME" ]; then
    [ ${#VZTMPL[@]} -gt 0 ] || die "no active storage for templates on ${SSH_DEST} (pvesm status --content vztmpl)"
    tstore=${F_TSTORE:-$(pve_setting CT_TEMPLATE_STORAGE local)}
    if ! in_list "$tstore" "${VZTMPL[@]}"; then
      if [ -n "$F_TSTORE" ]; then usage_error "--template-storage: '$F_TSTORE' isn't a template storage on ${SSH_DEST} (${VZTMPL[*]})"; fi
      tstore=${VZTMPL[0]}
    fi
    [ -n "$F_TSTORE" ] || pick tstore "Download the template to which storage?" "$tstore" "${VZTMPL[@]}"
    TPL_VOLID=$tstore:vztmpl/$TPL_NAME
  fi

  # The plan.
  local net="name=eth0,bridge=$bridge" cmds=() c
  [ -z "$vlan" ] || net="$net,tag=$vlan"
  net="$net,ip=$ip"
  [ -z "$gateway" ] || net="$net,gw=$gateway"
  yn() { [ "$1" = yes ] && echo 1 || echo 0; }
  [ -z "$TPL_NAME" ] || cmds+=("pveam download $tstore $TPL_NAME")
  c="pct create $vmid $TPL_VOLID --hostname $host --cores $cores --memory $memory --swap $swap"
  c="$c --rootfs $storage:$disk --net0 $net --unprivileged $(yn "$unpriv")"
  [ -z "$features" ] || c="$c --features $features"
  c="$c --onboot $(yn "$onboot")"
  cmds+=("$c")
  [ "$start" = no ] || cmds+=("pct start $vmid")

  step "Create container $vmid ($host) on ${SSH_DEST}"
  info "It will run:"
  for c in "${cmds[@]}"; do info "  $c"; done
  if ! confirm "Create container $vmid ($host) on ${SSH_DEST}?"; then
    info "Nothing changed (unattended runs need --yes)."
    exit 1
  fi
  for c in "${cmds[@]}"; do
    step "$c"
    if ! ssh_run "$c"; then
      case "$c" in
        "pveam download"*) die "the download failed: nothing was created" ;;
        "pct create"*) die "pct create failed (above)${TPL_NAME:+; the template stays downloaded as $TPL_VOLID}" ;;
        *) die "container $vmid was created but didn't start (h9g <host> ct/$vmid start)" ;;
      esac
    fi
  done
  ok "created container $vmid ($host)${TPL_NAME:+ from the newly downloaded $TPL_VOLID}"
  result vmid "$vmid"
  result guest "ct/$vmid"
  result hostname "$host"

  if [ "$start" = yes ]; then
    local addr='' i=0
    while [ $i -lt 15 ]; do
      addr=$(ssh_run "pct exec $vmid -- ip -4 -o addr show eth0 2>/dev/null" 2>/dev/null \
        | awk '{ for (i = 1; i < NF; i++) if ($i == "inet") { sub(/\/.*/, "", $(i + 1)); print $(i + 1); exit } }') || true
      [ -z "$addr" ] || break
      i=$((i + 1)); sleep 1
    done
    if [ -n "$addr" ]; then ok "container $vmid is running at $addr"; result address "$addr"
    else info "container $vmid is running; no IPv4 address yet (h9g <host> ct/$vmid info)"; fi
  fi
  info "Get in with: h9g <host> ct/$vmid shell"
}
run
