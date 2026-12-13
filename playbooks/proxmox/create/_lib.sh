# shellcheck shell=bash
# shellcheck disable=SC2034  # its variables are read by the actions
# What the create actions share: lib/, the flags (each action takes those its
# @flags lists: flag_ok), the checks, and the target. Sourced by every action
# after it sets ACTION.
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../../.." && pwd)/lib}
# shellcheck source=../../../lib/common.sh
source "$LIB/common.sh"

ACTION=${ACTION:-} LIST=0
F_TEMPLATE='' F_TSTORE='' F_VMID='' F_HOSTNAME='' F_STORAGE='' F_DISK='' F_CORES='' F_MEMORY='' F_SWAP=''
F_BRIDGE='' F_VLAN='' F_IP='' F_GATEWAY='' F_UNPRIV='' F_FEATURES='' F_ONBOOT='' F_START=''
G_VLAN=0 G_FEATURES=0 G_GATEWAY=0   # given, so an empty value counts
# shellcheck disable=SC2034  # TARGET_* are read by choose_ssh_target
while [ $# -gt 0 ]; do
  flag_ok "$1" || usage_error "unknown argument: $1 (try --help)"
  case "$1" in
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
    *) usage_error "unexpected word: $1 (try --help)" ;;
  esac
  shift
done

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

