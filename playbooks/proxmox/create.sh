#!/usr/bin/env bash
# @name: Create a container
# @description: Create an LXC container on a Proxmox VE host (the newest Alpine by default)
# @kind: create
# @args: [templates|ct]
# @flags: [--action templates|ct] [--list] [--template TEMPLATE] [--vmid ID] [--hostname NAME] [--storage STORAGE] [--disk GB] [--cores N] [--memory MIB] [--swap MIB] [--bridge BRIDGE] [--vlan TAG] [--ip ADDRESS] [--gateway IP] [--unprivileged yes|no] [--features SPEC] [--onboot yes|no] [--start yes|no] [--template-storage STORAGE] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks: ct=template vmid:new hostname:new storage disk cores memory swap bridge vlan ip gateway unprivileged features onboot start template-storage
# @results: vmid, guest, hostname, address
# @tags: proxmox, pve, lxc, container, ct, alpine, create, deploy, new
#
# Creates an LXC container (docs/STANDARD.md §7.6). Every field is asked,
# offering a default from settings; every question has a flag, so it also
# runs unattended. Templates, storages and bridges come from the host.
#
# Actions:
#   templates   what a new container can use: the next free id, downloaded
#               templates, Alpine templates to download, storages, bridges
#               (read-only; the default)
#   ct          create a container: shows the exact pveam/pct commands, then
#               asks before running them
#
#   h9g pve create ct                      ask everything
#   h9g pve create ct --hostname dns --yes the newest Alpine, defaults
#
# Fields (default in brackets; PVE_CT_* settings change them, and a host's own
# <PREFIX>_CT_* settings win for that host):
#   --template T          alpine = the newest Alpine in the host's template
#                         index (downloaded first if needed) [PVE_CT_TEMPLATE,
#                         alpine]; or a downloaded volume (local:vztmpl/...),
#                         or a name from `pveam available` (downloaded first)
#   --template-storage S  where a template is downloaded to
#                         [PVE_CT_TEMPLATE_STORAGE, else local]
#   --vmid ID             [the next free id]
#   --hostname NAME       [alpine-<id> for Alpine, ct-<id> otherwise]
#   --storage S           the root disk's storage [PVE_CT_STORAGE, else
#                         local-lvm, local-zfs or the first one]
#   --disk GB             root disk size [PVE_CT_DISK, 4]
#   --cores N, --memory MIB, --swap MIB   [PVE_CT_CORES 1, PVE_CT_MEMORY 512,
#                         PVE_CT_SWAP 512]
#   --bridge BR           [PVE_CT_BRIDGE, vmbr0]
#   --vlan TAG            1-4094; empty for none [PVE_CT_VLAN]
#   --ip ADDRESS          dhcp, or an IPv4 address with its prefix
#                         (198.51.100.50/24) [dhcp]
#   --gateway IP          with a static --ip only
#   --unprivileged yes|no [yes]
#   --features SPEC       Proxmox's features string, empty for none
#                         [nesting=1]
#   --onboot yes|no       start with the host [no]
#   --start yes|no        start it once created [yes]
#
# No root password is set: get in with `h9g <host> ct/<id> shell`
# (pct enter). The Alpine template has no ssh server.
#
# --list prints the templates --template takes, as tab-separated
# `template<TAB>name` rows (read-only). Once created it reports `result`
# rows (vmid, guest, hostname, address) for chains (STANDARD.md §7.9). Unattended runs need --yes; without
# it the plan is shown and nothing is changed. Creating VMs (create vm) is
# not built yet.

set -euo pipefail
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../.." && pwd)/lib}
# shellcheck source=../../lib/common.sh
source "$LIB/common.sh"

# shellcheck disable=SC2034  # read by action_menu (lib/common.sh)
ACTIONS=(
  "templates|What a new container can use (read-only)"
  "ct|Create a container"
)

ACTION='' LIST=0
F_TEMPLATE='' F_TSTORE='' F_VMID='' F_HOSTNAME='' F_STORAGE='' F_DISK='' F_CORES='' F_MEMORY='' F_SWAP=''
F_BRIDGE='' F_VLAN='' F_IP='' F_GATEWAY='' F_UNPRIV='' F_FEATURES='' F_ONBOOT='' F_START=''
G_VLAN=0 G_FEATURES=0 G_GATEWAY=0   # given, so an empty value counts
# shellcheck disable=SC2034  # TARGET_* are read by choose_ssh_target
while [ $# -gt 0 ]; do
  case "$1" in
    --action) need_value "$@"; shift; ACTION=$1 ;;
    --list) LIST=1 ;;
    --template) need_value "$@"; shift; F_TEMPLATE=$1 ;;
    --template-storage) need_value "$@"; shift; F_TSTORE=$1 ;;
    --vmid) need_value "$@"; shift; F_VMID=$1 ;;
    --hostname) need_value "$@"; shift; F_HOSTNAME=$1 ;;
    --storage) need_value "$@"; shift; F_STORAGE=$1 ;;
    --disk) need_value "$@"; shift; F_DISK=$1 ;;
    --cores) need_value "$@"; shift; F_CORES=$1 ;;
    --memory) need_value "$@"; shift; F_MEMORY=$1 ;;
    --swap) need_value "$@"; shift; F_SWAP=$1 ;;
    --bridge) need_value "$@"; shift; F_BRIDGE=$1 ;;
    --vlan) need_arg "$@"; shift; F_VLAN=$1; G_VLAN=1 ;;
    --ip) need_value "$@"; shift; F_IP=$1 ;;
    --gateway) need_arg "$@"; shift; F_GATEWAY=$1; G_GATEWAY=1 ;;
    --unprivileged) need_value "$@"; shift; F_UNPRIV=$1 ;;
    --features) need_arg "$@"; shift; F_FEATURES=$1; G_FEATURES=1 ;;
    --onboot) need_value "$@"; shift; F_ONBOOT=$1 ;;
    --start) need_value "$@"; shift; F_START=$1 ;;
    --host) need_value "$@"; shift; TARGET_HOST=$1 ;;
    --port) need_value "$@"; shift; TARGET_PORT=$1 ;;
    --user) need_value "$@"; shift; TARGET_USER=$1 ;;
    --ssh-alias) need_value "$@"; shift; TARGET_ALIAS=$1 ;;
    --yes|-y) export HOMELAB_ASSUME_YES=1 ;;
    -h|--help) show_help "$0"; exit 0 ;;
    vm) usage_error "creating VMs isn't built yet (docs/STANDARD.md §7.6): create ct makes a container" ;;
    -*) usage_error "unknown argument: $1 (try --help)" ;;
    *) [ -z "$ACTION" ] || usage_error "unexpected word: $1 (try --help)"; ACTION=$1 ;;
  esac
  shift
done
action_check "$ACTION"

# ------------------------------------------------------------------ checks
# check_field NAME VALUE -> 0 when VALUE is well-formed for the field, else a
# message on stderr. Values reach a remote command only after this (and,
# for names, after being found on the host).

valid_ipv4() { # A.B.C.D, each 0-255
  local IFS=. o
  [[ $1 =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || return 1
  for o in $1; do [ "$o" -le 255 ] || return 1; done
}

check_field() {
  local f=$1 v=$2 why=''
  case "$f" in
    vmid) [[ $v =~ ^[1-9][0-9]{2,8}$ ]] || why="a number from 100 up" ;;
    hostname) [[ $v =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,61}[A-Za-z0-9])?$ ]] || why="letters, digits, '-' and '.'" ;;
    template) [[ $v =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*(:vztmpl/[A-Za-z0-9][A-Za-z0-9_.+-]*)?$ ]] || why="alpine, a template name or storage:vztmpl/file" ;;
    storage|template-storage|bridge) [[ $v =~ ^[A-Za-z][A-Za-z0-9_.-]{0,63}$ ]] || why="a name" ;;
    disk) [[ $v =~ ^[1-9][0-9]{0,4}$ ]] || why="a size in GB" ;;
    cores) [[ $v =~ ^[1-9][0-9]{0,2}$ ]] || why="a number of cores" ;;
    memory) [[ $v =~ ^[1-9][0-9]{1,6}$ ]] || why="MiB, at least 10" ;;
    swap) [[ $v =~ ^(0|[1-9][0-9]{0,6})$ ]] || why="MiB (0 for none)" ;;
    vlan) [ -z "$v" ] || { [[ $v =~ ^[1-9][0-9]{0,3}$ ]] && [ "$v" -le 4094 ]; } || why="1 to 4094, or empty" ;;
    ip) [ "$v" = dhcp ] || { [[ $v =~ ^[0-9.]+/[0-9]{1,2}$ ]] && valid_ipv4 "${v%/*}" && [ "${v#*/}" -le 32 ]; } \
          || why="dhcp or an IPv4 address with its prefix (198.51.100.50/24)" ;;
    gateway) [ -z "$v" ] || valid_ipv4 "$v" || why="an IPv4 address, or empty" ;;
    unprivileged|onboot|start) case "$v" in yes|no) ;; *) why="yes or no" ;; esac ;;
    features) [ -z "$v" ] || [[ $v =~ ^[a-z]+=[A-Za-z0-9\;]+(,[a-z]+=[A-Za-z0-9\;]+)*$ ]] || why="key=value[,key=value] (nesting=1), or empty" ;;
  esac
  [ -z "$why" ] && return 0
  error "--$f: '$v' isn't $why"
  return 1
}

check_flag() { [ -z "$2" ] || check_field "$1" "$2" || exit 2; }
check_flag template "$F_TEMPLATE"; check_flag template-storage "$F_TSTORE"; check_flag vmid "$F_VMID"
check_flag hostname "$F_HOSTNAME"; check_flag storage "$F_STORAGE"; check_flag disk "$F_DISK"
check_flag cores "$F_CORES"; check_flag memory "$F_MEMORY"; check_flag swap "$F_SWAP"
check_flag bridge "$F_BRIDGE"; check_flag vlan "$F_VLAN"; check_flag ip "$F_IP"; check_flag gateway "$F_GATEWAY"
check_flag unprivileged "$F_UNPRIV"; check_flag features "$F_FEATURES"; check_flag onboot "$F_ONBOOT"
check_flag start "$F_START"
if [ "$F_IP" = dhcp ] && [ -n "$F_GATEWAY" ]; then usage_error "--gateway goes with a static --ip, not dhcp"; fi

require_cmd ssh

# pve_setting NAME DEFAULT -> the host's own <PREFIX>_NAME (TARGET_KEY
# PVE2_HOST: PVE2_CT_DISK), else PVE_NAME, else DEFAULT.
pve_setting() {
  local p=${TARGET_KEY:-PVE_HOST} v=''
  p=${p%_HOST}
  case "$p" in ''|*[!A-Z0-9_]*) p=PVE ;; esac
  eval "v=\${${p}_$1:-\${PVE_$1:-}}"
  printf '%s' "${v:-$2}"
}

choose_ssh_target "Proxmox host" "${PVE_HOST:-}" "${PVE_SSH_PORT:-22}" "${PVE_SSH_USER:-root}"
[ "$LIST" = 1 ] || info "using ${SSH_DEST}${SSH_PORT:+ port $SSH_PORT}"
ssh_run true 2>/dev/null || die "can't SSH to ${SSH_DEST}${SSH_PORT:+:$SSH_PORT} (host down, wrong port, or key not authorized)"
ssh_run 'command -v pct >/dev/null && command -v pveam >/dev/null && command -v pvesm >/dev/null' 2>/dev/null \
  || die "${SSH_DEST} isn't a Proxmox host (no pct/pveam/pvesm)"

# ------------------------------------------------------------------ what the host has

NEXTID='' USED=' ' ROOTDIR=() VZTMPL=() TEMPLATES=() AVAILABLE=() BRIDGES=()
inventory() { # read-only: one ssh call, tab-separated rows
  ssh_script <<'REMOTE'
id=$(pvesh get /cluster/nextid 2>/dev/null) && printf 'nextid\t%s\n' "$id"
{ qm list 2>/dev/null; pct list 2>/dev/null; } | awk '$1 ~ /^[0-9]+$/ { printf "guest\t%s\n", $1 }'
pvesm status --content rootdir 2>/dev/null | awk 'NR > 1 && $3 == "active" { printf "rootdir\t%s\n", $1 }'
for s in $(pvesm status --content vztmpl 2>/dev/null | awk 'NR > 1 && $3 == "active" { print $1 }'); do
  printf 'vztmpl\t%s\n' "$s"
  pveam list "$s" 2>/dev/null | awk '$1 ~ /:vztmpl\// { print $1 }' | sort -rV | awk '{ printf "template\t%s\n", $1 }'
done
pveam available --section system 2>/dev/null | awk 'NF >= 2 { print $2 }' | sort -rV | awk '{ printf "available\t%s\n", $1 }'
ip -o link show type bridge 2>/dev/null | awk -F': ' '{ sub(/@.*/, "", $2); printf "bridge\t%s\n", $2 }'
REMOTE
}
while IFS="$(printf '\t')" read -r kind val; do
  # Names the checks would refuse never become options.
  case "$kind" in
    nextid) [[ $val =~ ^[0-9]+$ ]] && NEXTID=$val ;;
    guest) USED="$USED$val " ;;
    rootdir) check_field storage "$val" 2>/dev/null && ROOTDIR+=("$val") ;;
    vztmpl) check_field storage "$val" 2>/dev/null && VZTMPL+=("$val") ;;
    template) check_field template "$val" 2>/dev/null && TEMPLATES+=("$val") ;;
    available) check_field template "$val" 2>/dev/null && AVAILABLE+=("$val") ;;
    bridge) check_field bridge "$val" 2>/dev/null && BRIDGES+=("$val") ;;
  esac
done <<EOF
$(inventory)
EOF
if [ -z "$NEXTID" ]; then   # no pvesh: one above the highest id in use
  NEXTID=100
  for id in $USED; do [ "$id" -lt "$NEXTID" ] || NEXTID=$((id + 1)); done
fi

in_list() { # VALUE ITEM... -> 0 when VALUE is one of the items
  local v=$1 i; shift
  for i in "$@"; do [ "$i" = "$v" ] && return 0; done
  return 1
}

# newest_alpine -> sets ALPINE_NAME (newest in the index) and ALPINE_VOLID
# (that one downloaded; without an index entry, the newest downloaded).
ALPINE_NAME='' ALPINE_VOLID=''
newest_alpine() {
  local t
  for t in ${AVAILABLE[@]+"${AVAILABLE[@]}"}; do case "$t" in alpine-*) ALPINE_NAME=$t; break ;; esac; done
  for t in ${TEMPLATES[@]+"${TEMPLATES[@]}"}; do
    case "$t" in
      */"$ALPINE_NAME") [ -n "$ALPINE_NAME" ] && { ALPINE_VOLID=$t; return 0; } ;;
      */alpine-*) [ -n "$ALPINE_NAME" ] || [ -n "$ALPINE_VOLID" ] || ALPINE_VOLID=$t ;;
    esac
  done
}
newest_alpine

# resolve_template T -> TPL_VOLID (downloaded) or TPL_NAME (to download), 1 if unknown.
TPL_VOLID='' TPL_NAME=''
resolve_template() {
  local t
  TPL_VOLID='' TPL_NAME=''
  case "$1" in
    alpine)
      if [ -n "$ALPINE_VOLID" ]; then TPL_VOLID=$ALPINE_VOLID
      elif [ -n "$ALPINE_NAME" ]; then TPL_NAME=$ALPINE_NAME
      else return 1; fi ;;
    *:vztmpl/*) in_list "$1" ${TEMPLATES[@]+"${TEMPLATES[@]}"} && TPL_VOLID=$1 ;;
    *)
      for t in ${TEMPLATES[@]+"${TEMPLATES[@]}"}; do
        if [ "${t#*:vztmpl/}" = "$1" ]; then TPL_VOLID=$t; return 0; fi
      done
      in_list "$1" ${AVAILABLE[@]+"${AVAILABLE[@]}"} && TPL_NAME=$1 ;;
  esac
  [ -n "$TPL_VOLID$TPL_NAME" ]
}

no_alpine() {
  die "no Alpine template on ${SSH_DEST}, downloaded or in its index: refresh the index with
      h9g <host> -- pveam update"
}

if [ "$LIST" = 1 ]; then
  [ -z "$ALPINE_NAME$ALPINE_VOLID" ] || printf 'template\talpine\tnewest Alpine: %s\n' "${ALPINE_VOLID:-$ALPINE_NAME}"
  for t in ${TEMPLATES[@]+"${TEMPLATES[@]}"}; do printf 'template\t%s\tdownloaded\n' "$t"; done
  for t in ${AVAILABLE[@]+"${AVAILABLE[@]}"}; do printf 'template\t%s\tdownload\n' "$t"; done
  exit 0
fi

# ------------------------------------------------------------------ asking

# pick VAR "Question" DEFAULT OPTION... -> VAR = the chosen option (the
# default first, so Enter and unattended runs take it).
pick() {
  local _var=$1 _q=$2 _def=$3 _o _n opts=(); shift 3
  opts=("$_def")
  for _o in "$@"; do [ "$_o" = "$_def" ] || opts+=("$_o"); done
  choose _n "$_q" "${opts[@]}"
  printf -v "$_var" '%s' "${opts[$((_n - 1))]}"
}

# field VAR NAME "Question" DEFAULT GIVEN VALUE -> VAR = VALUE when the flag
# was given (GIVEN 1), else asks (default DEFAULT) until the answer passes
# check_field.
field() {
  local _var=$1 _f=$2 _q=$3 _def=$4 _given=$5 _v=${6:-}
  if [ "$_given" != 1 ]; then
    while :; do
      ask _v "$_q" "$_def"
      check_field "$_f" "$_v" && break
      is_interactive || exit 2
    done
  fi
  printf -v "$_var" '%s' "$_v"
}
given() { [ -n "$1" ] && echo 1 || echo 0; }

action_templates() {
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

action_ct() {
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

action_menu "$ACTION" templates
