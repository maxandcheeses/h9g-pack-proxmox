# shellcheck shell=bash
# shellcheck disable=SC2034  # its variables are read by the actions
# What the create actions share (playbook.json says what each takes; h9g
# checks the inputs' patterns first): lib/, the field checks names from the
# host must pass too, the connection, and what the host has (one read-only
# ssh call): the next free id, templates, storages, bridges.
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../../.." && pwd)/lib}
# shellcheck source=/dev/null
source "$LIB/common.sh"
# shellcheck source=/dev/null
source "$LIB/h9g.sh"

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
  printf "h9g: --%s: '%s' isn't %s\n" "$f" "$v" "$why" >&2
  return 1
}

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
ssh_run 'command -v pct >/dev/null && command -v pveam >/dev/null && command -v pvesm >/dev/null' 2>/dev/null \
  || die "can't reach ${SSH_DEST}, or it isn't a Proxmox host (no pct/pveam/pvesm)"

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
  h9g_refuse "no Alpine template on ${SSH_DEST}, downloaded or in its index: refresh the index (h9g <host> -- pveam update)"
}
