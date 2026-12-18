# shellcheck shell=bash
# shellcheck disable=SC2034  # its variables are read by the actions
# What the ct-docker actions share: lib/, the container (H9G_GUEST: this
# playbook runs for a container, `for: guest:ct`), the connection to its
# Proxmox host, and reading its state from the host and from inside (pct
# exec: the container needs no ssh server of its own).
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../../.." && pwd)/lib}
# shellcheck source=/dev/null
source "$LIB/common.sh"
# shellcheck source=/dev/null
source "$LIB/h9g.sh"

VMID=${H9G_GUEST:-}
[[ $VMID =~ ^[1-9][0-9]{2,8}$ ]] || h9g_refuse "which container? It runs for one: h9g <host> ct/ID ct-docker ... (got '${VMID}')"

# The public key(s) for the ssh action, checked before anything connects:
# type, base64 and a plain comment, so a key can't carry shell syntax.
KEYS=() SSH_KEY=${H9G_IN_SSH_KEY:-}
load_keys() {
  local f=$SSH_KEY line
  if [ -z "$f" ]; then
    for f in "$HOME/.ssh/id_ed25519.pub" "$HOME/.ssh/id_ecdsa.pub" "$HOME/.ssh/id_rsa.pub" ''; do [ -z "$f" ] || [ ! -f "$f" ] || break; done
    [ -n "$f" ] || h9g_refuse "no public key in ~/.ssh (id_ed25519.pub, id_ecdsa.pub, id_rsa.pub): give --ssh-key FILE"
  fi
  [ -f "$f" ] || h9g_refuse "--ssh-key: no such file: $f"
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    [[ $line =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-ssh-ed25519@openssh\.com|sk-ecdsa-sha2-nistp256@openssh\.com)\ [A-Za-z0-9+/]+=*(\ [A-Za-z0-9@._+-]+)?$ ]] \
      || h9g_refuse "--ssh-key: $f has a line that isn't a public key (type, key, and a comment of letters, digits and @._+-)"
    KEYS+=("$line")
  done <"$f"
  [ ${#KEYS[@]} -gt 0 ] || h9g_refuse "--ssh-key: $f is empty"
  SSH_KEY=$f
}

require_cmd ssh
choose_ssh_target "Proxmox host" "${PVE_HOST:-}" "${PVE_SSH_PORT:-22}" "${PVE_SSH_USER:-root}"
ssh_run 'command -v pct >/dev/null' 2>/dev/null || die "can't reach ${SSH_DEST}, or it isn't a Proxmox host (no pct)"

# inside_script MARK -> runs the sh script on stdin inside the container
# (pct exec on the Proxmox host).
inside_script() {
  local mark=$1
  { printf 'vmid=%s\n' "$VMID"
    printf '%s\n' "pct exec \"\$vmid\" -- sh -s <<'HOMELAB_INNER'" "# homelab: $mark"
    cat
    printf '%s\n' HOMELAB_INNER
  } | ssh_script
}
# inside MARK CMD... -> runs the commands inside the container (set -e), output shown.
inside() { local mark=$1; shift; printf '%s\n' 'set -e' "$@" | inside_script "$mark"; }

host_state_sh() {
  cat <<'SH'
pct status "$vmid" >/dev/null 2>&1 || exit 0
printf 'status\t%s\n' "$(pct status "$vmid" | awk '{ print $2 }')"
pct config "$vmid" | awk -F': ' '$1 == "features" || $1 == "unprivileged" || $1 == "hostname" { printf "%s\t%s\n", $1, $2 }'
SH
}

probe_sh() {
  cat <<'SH'
. /etc/os-release 2>/dev/null || true
printf 'os\t%s\nversion\t%s\n' "${ID:-unknown}" "${VERSION_ID:-}"
v=$(docker --version 2>/dev/null) && printf 'docker\t%s\n' "$v"
v=$(docker compose version --short 2>/dev/null) && printf 'compose\t%s\n' "$v"
docker info >/dev/null 2>&1 && printf 'service\trunning\n'
{ command -v sshd >/dev/null 2>&1 || [ -x /usr/sbin/sshd ]; } && printf 'sshd\tyes\n'
a=$(ip -4 -o addr show eth0 2>/dev/null | awk '{ for (i = 1; i < NF; i++) if ($i == "inet") { sub(/\/.*/, "", $(i + 1)); print $(i + 1); exit } }')
printf 'address\t%s\n' "$a"
SH
}

# CT_* from the host: status, hostname, features, unprivileged.
CT_STATUS='' CT_NAME='' CT_FEATURES='' CT_UNPRIV=0
host_state() {
  local k v
  CT_STATUS='' CT_NAME='' CT_FEATURES='' CT_UNPRIV=0
  while IFS="$(printf '\t')" read -r k v; do
    case "$k" in
      status) CT_STATUS=$v ;;
      hostname) CT_NAME=$v ;;
      features) CT_FEATURES=$v ;;
      unprivileged) CT_UNPRIV=$v ;;
    esac
  done <<EOF
$({ printf 'vmid=%s\n' "$VMID"; host_state_sh; } | ssh_script)
EOF
  [ -n "$CT_STATUS" ] || h9g_refuse "no container $VMID on ${SSH_DEST}"
}

# OS_* from inside a running container.
OS_ID='' OS_VERSION='' DOCKER='' COMPOSE='' SERVICE=no SSHD=no ADDRESS=''
probe() {
  local k v
  OS_ID='' OS_VERSION='' DOCKER='' COMPOSE='' SERVICE=no SSHD=no ADDRESS=''
  while IFS="$(printf '\t')" read -r k v; do
    case "$k" in
      os) OS_ID=$v ;;
      version) OS_VERSION=$v ;;
      docker) DOCKER=$v ;;
      compose) COMPOSE=$v ;;
      service) SERVICE=$v ;;
      sshd) SSHD=$v ;;
      address) [[ $v =~ ^[0-9.]+$ ]] && ADDRESS=$v ;;
    esac
  done <<EOF
$(probe_sh | inside_script probe 2>/dev/null)
EOF
}

ct_state() { host_state; WHAT="container $VMID${CT_NAME:+ ($CT_NAME)}"; }

wait_for_ct() { wait_until 60 2 "$WHAT" ssh_run "pct exec $VMID -- true" || die "$WHAT didn't come up"; }

report_results() {
  h9g_result vmid "$VMID"
  h9g_result guest "ct/$VMID"
  [ -z "$DOCKER" ] || h9g_result docker "$DOCKER"
  [ -z "$ADDRESS" ] || h9g_result address "$ADDRESS"
}

# features_for_docker CURRENT UNPRIVILEGED -> CURRENT with nesting=1 (and
# keyctl=1 when unprivileged); unchanged when they're already on.
features_for_docker() {
  local out='' kv parts=() nest=0 key=0
  IFS=, read -r -a parts <<<"$1"
  for kv in ${parts[@]+"${parts[@]}"}; do
    case "$kv" in
      nesting=*) kv=nesting=1; nest=1 ;;
      keyctl=*) if [ "$2" = 1 ]; then kv=keyctl=1; fi; key=1 ;;
    esac
    out=${out:+$out,}$kv
  done
  [ "$nest" = 1 ] || out=${out:+$out,}nesting=1
  [ "$2" != 1 ] || [ "$key" = 1 ] || out=$out,keyctl=1
  printf '%s' "$out"
}


# plan_or_apply DESC MARK -> the plan (START_CMDS: host commands that come
# first, a start or restart among them; INSIDE: commands inside the
# container, run as one script), or, applying, runs them in that order.
START_CMDS=() INSIDE=()
plan_or_apply() {
  local desc=$1 mark=$2 c
  if h9g_planning; then
    printf '%s\n' "$desc"
    for c in ${START_CMDS[@]+"${START_CMDS[@]}"}; do h9g_plan "$c"; done
    for c in ${INSIDE[@]+"${INSIDE[@]}"}; do h9g_plan "pct exec $VMID -- $c"; done
    exit 0
  fi
  step "$desc"
  for c in ${START_CMDS[@]+"${START_CMDS[@]}"}; do
    info "\$ $c"
    ssh_run "$c" || die "'$c' failed on ${SSH_DEST}"
  done
  [ ${#START_CMDS[@]} -eq 0 ] || wait_for_ct
  [ ${#INSIDE[@]} -eq 0 ] || inside "$mark" "${INSIDE[@]}" || die "it failed in $WHAT (above)"
}
