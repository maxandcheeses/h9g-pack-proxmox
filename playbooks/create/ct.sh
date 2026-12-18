#!/usr/bin/env bash
# create ct: a new container (docs/STANDARD.md §7.6). Every field is an
# input; an empty one takes its default from the host's settings, and names
# (template, storage, bridge) must be on the host. The plan is the exact
# pveam/pct commands.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"

given() { eval "[ -n \"\${H9G_IN_$1+set}\" ]"; }          # given, maybe empty
val() { eval "printf '%s' \"\${H9G_IN_$1:-}\""; }
yn() { [ "$1" = 1 ] && echo 1 || echo 0; }

# Template.
tpl=$(val TEMPLATE); [ -n "$tpl" ] || tpl=$(pve_setting CT_TEMPLATE alpine)
check_field template "$tpl" || exit 2
if ! resolve_template "$tpl"; then
  [ "$tpl" != alpine ] || no_alpine
  h9g_refuse "--template: '$tpl' isn't on ${SSH_DEST} or in its index (see: create templates)"
fi

# Id and name.
vmid=$(val VMID); [ -n "$vmid" ] || vmid=$NEXTID
check_field vmid "$vmid" || exit 2
case "$USED" in *" $vmid "*) h9g_refuse "--vmid: $vmid is in use on ${SSH_DEST} (the next free one is $NEXTID)" ;; esac
host=$(val HOSTNAME)
if [ -z "$host" ]; then case "${TPL_VOLID:-$TPL_NAME}" in *alpine-*) host=alpine-$vmid ;; *) host=ct-$vmid ;; esac; fi
check_field hostname "$host" || exit 2

# Storage.
[ ${#ROOTDIR[@]} -gt 0 ] || h9g_refuse "no active storage for containers on ${SSH_DEST} (pvesm status --content rootdir)"
storage=$(val STORAGE)
if [ -n "$storage" ]; then
  in_list "$storage" "${ROOTDIR[@]}" || h9g_refuse "--storage: '$storage' isn't a container storage on ${SSH_DEST} (${ROOTDIR[*]})"
else
  storage=$(pve_setting CT_STORAGE '')
  if [ -z "$storage" ] || ! in_list "$storage" "${ROOTDIR[@]}"; then
    storage=${ROOTDIR[0]}
    for t in local-lvm local-zfs; do in_list "$t" "${ROOTDIR[@]}" && { storage=$t; break; }; done
  fi
fi
disk=$(val DISK); [ -n "$disk" ] || disk=$(pve_setting CT_DISK 4)
cores=$(val CORES); [ -n "$cores" ] || cores=$(pve_setting CT_CORES 1)
memory=$(val MEMORY); [ -n "$memory" ] || memory=$(pve_setting CT_MEMORY 512)
swap=$(val SWAP); [ -n "$swap" ] || swap=$(pve_setting CT_SWAP 512)
for f in disk cores memory swap; do check_field "$f" "${!f}" || exit 2; done

# Network.
[ ${#BRIDGES[@]} -gt 0 ] || h9g_refuse "no network bridge on ${SSH_DEST} (ip link show type bridge)"
bridge=$(val BRIDGE)
if [ -n "$bridge" ]; then
  in_list "$bridge" "${BRIDGES[@]}" || h9g_refuse "--bridge: '$bridge' isn't a bridge on ${SSH_DEST} (${BRIDGES[*]})"
else
  bridge=$(pve_setting CT_BRIDGE vmbr0)
  in_list "$bridge" "${BRIDGES[@]}" || bridge=${BRIDGES[0]}
fi
if given VLAN; then vlan=$(val VLAN); else vlan=$(pve_setting CT_VLAN ''); fi
ip=$(val IP); [ -n "$ip" ] || ip=dhcp
gateway=$(val GATEWAY)
for f in vlan ip gateway; do check_field "$f" "${!f}" || exit 2; done
if [ "$ip" = dhcp ] && [ -n "$gateway" ]; then h9g_refuse "--gateway goes with a static --ip, not dhcp"; fi

# Options.
unpriv=${H9G_IN_UNPRIVILEGED:-1}
if given FEATURES; then features=$(val FEATURES)
elif [ "$unpriv" = 1 ]; then features=nesting=1
else features=''; fi
check_field features "$features" || exit 2
onboot=${H9G_IN_ONBOOT:-0} start=${H9G_IN_START:-1}

# Where a template is downloaded to (only when one is).
tstore=''
if [ -n "$TPL_NAME" ]; then
  [ ${#VZTMPL[@]} -gt 0 ] || h9g_refuse "no active storage for templates on ${SSH_DEST} (pvesm status --content vztmpl)"
  tstore=$(val TEMPLATE_STORAGE)
  if [ -n "$tstore" ]; then
    in_list "$tstore" "${VZTMPL[@]}" || h9g_refuse "--template-storage: '$tstore' isn't a template storage on ${SSH_DEST} (${VZTMPL[*]})"
  else
    tstore=$(pve_setting CT_TEMPLATE_STORAGE local)
    in_list "$tstore" "${VZTMPL[@]}" || tstore=${VZTMPL[0]}
  fi
  TPL_VOLID=$tstore:vztmpl/$TPL_NAME
fi

# The plan.
net="name=eth0,bridge=$bridge"
[ -z "$vlan" ] || net="$net,tag=$vlan"
net="$net,ip=$ip"
[ -z "$gateway" ] || net="$net,gw=$gateway"
cmds=()
[ -z "$TPL_NAME" ] || cmds+=("pveam download $tstore $TPL_NAME")
c="pct create $vmid $TPL_VOLID --hostname $host --cores $cores --memory $memory --swap $swap"
c="$c --rootfs $storage:$disk --net0 $net --unprivileged $(yn "$unpriv")"
[ -z "$features" ] || c="$c --features $features"
c="$c --onboot $(yn "$onboot")"
cmds+=("$c")
[ "$start" != 1 ] || cmds+=("pct start $vmid")

if h9g_planning; then
  printf 'Create container %s (%s) on %s%s\n' "$vmid" "$host" "$SSH_DEST" "${TPL_NAME:+, downloading $TPL_NAME first}"
  for c in "${cmds[@]}"; do h9g_plan "$c"; done
  exit 0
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
h9g_result vmid "$vmid"
h9g_result guest "ct/$vmid"
h9g_result hostname "$host"
if [ "$start" = 1 ]; then
  addr='' i=0
  while [ $i -lt 15 ]; do
    addr=$(ssh_run "pct exec $vmid -- ip -4 -o addr show eth0 2>/dev/null" 2>/dev/null \
      | awk '{ for (i = 1; i < NF; i++) if ($i == "inet") { sub(/\/.*/, "", $(i + 1)); print $(i + 1); exit } }') || true
    [ -z "$addr" ] || break
    i=$((i + 1)); sleep 1
  done
  if [ -n "$addr" ]; then ok "container $vmid is running at $addr"; h9g_result address "$addr"
  else info "container $vmid is running; no IPv4 address yet (h9g <host> ct/$vmid info)"; fi
fi
info "Get in with: h9g <host> ct/$vmid shell"
