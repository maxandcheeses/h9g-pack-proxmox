#!/usr/bin/env bash
# @name: Docker in a container
# @description: Install Docker (and optionally sshd with your key) inside a Proxmox LXC container
# @kind: actions
# @guests: ct
# @flags: [--action status|install|ssh] [--vmid ID] [--ssh-key FILE] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks: status=vmid; install=vmid; ssh=vmid ssh-key
# @results: vmid, guest, docker, address, ssh-user
# @tags: proxmox, pve, lxc, container, ct, docker, compose, install, ssh
#
# Works inside the container through the Proxmox host (pct exec), so the
# container needs no ssh server of its own.
#
# Actions:
#   status    the container's OS, Docker and Compose versions, whether the
#             daemon runs, sshd, its address and LXC features (read-only;
#             the default)
#   install   install Docker and Compose from the distribution's packages
#             (Alpine: docker docker-cli-compose; Debian: docker.io
#             docker-compose; Ubuntu: docker.io docker-compose-v2; Fedora:
#             moby-engine docker-compose) and start it at boot. Docker in
#             LXC needs the nesting feature (and keyctl when unprivileged):
#             when they're missing the plan sets them, and restarts a
#             running container so they apply
#   ssh       install an ssh server and authorize your public key for root,
#             so h9g (and a chain's next step) can reach it as a
#             host: --ssh-key FILE [~/.ssh/id_ed25519.pub, id_ecdsa.pub or
#             id_rsa.pub, the first that exists]
#
# A stopped container is started first, after asking. Every change shows its
# commands and asks; unattended runs need --vmid and --yes. Afterwards it
# reports `result` rows (vmid, guest, docker, address) for chains
# (docs/STANDARD.md §7.9).

set -euo pipefail
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../.." && pwd)/lib}
# shellcheck source=../../lib/common.sh
source "$LIB/common.sh"

# shellcheck disable=SC2034  # read by action_menu (lib/common.sh)
ACTIONS=(
  "status|Docker status in a container (read-only)"
  "install|Install Docker in a container"
  "ssh|Install sshd and authorize your key"
)

ACTION='' VMID='' SSH_KEY=''
# shellcheck disable=SC2034  # TARGET_* are read by choose_ssh_target
while [ $# -gt 0 ]; do
  case "$1" in
    --action) need_value "$@"; shift; ACTION=$1 ;;
    --vmid) need_value "$@"; shift; VMID=$1 ;;
    --ssh-key) need_value "$@"; shift; SSH_KEY=$1 ;;
    --host) need_value "$@"; shift; TARGET_HOST=$1 ;;
    --port) need_value "$@"; shift; TARGET_PORT=$1 ;;
    --user) need_value "$@"; shift; TARGET_USER=$1 ;;
    --ssh-alias) need_value "$@"; shift; TARGET_ALIAS=$1 ;;
    --yes|-y) export HOMELAB_ASSUME_YES=1 ;;
    -h|--help) show_help "$0"; exit 0 ;;
    -*) usage_error "unknown argument: $1 (try --help)" ;;
    *) [ -z "$ACTION" ] || usage_error "unexpected word: $1 (try --help)"; ACTION=$1 ;;
  esac
  shift
done
action_check "$ACTION"
[[ -z $VMID || $VMID =~ ^[1-9][0-9]{2,8}$ ]] || usage_error "--vmid must be a container id (a number from 100 up): $VMID"
if [ -z "$VMID" ] && ! is_interactive; then usage_error "which container? Pass --vmid ID"; fi

# The public key(s) for the ssh action, checked before anything connects:
# type, base64 and a plain comment, so a key can't carry shell syntax.
KEYS=()
load_keys() {
  local f=$SSH_KEY line
  if [ -z "$f" ]; then
    for f in "$HOME/.ssh/id_ed25519.pub" "$HOME/.ssh/id_ecdsa.pub" "$HOME/.ssh/id_rsa.pub" ''; do [ -z "$f" ] || [ ! -f "$f" ] || break; done
    [ -n "$f" ] || usage_error "no public key in ~/.ssh (id_ed25519.pub, id_ecdsa.pub, id_rsa.pub): pass --ssh-key FILE"
  fi
  [ -f "$f" ] || usage_error "--ssh-key: no such file: $f"
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    [[ $line =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)|sk-ssh-ed25519@openssh\.com|sk-ecdsa-sha2-nistp256@openssh\.com)\ [A-Za-z0-9+/]+=*(\ [A-Za-z0-9@._+-]+)?$ ]] \
      || usage_error "--ssh-key: $f has a line that isn't a public key (type, key, and a comment of letters, digits and @._+-)"
    KEYS+=("$line")
  done <"$f"
  [ ${#KEYS[@]} -gt 0 ] || usage_error "--ssh-key: $f is empty"
  SSH_KEY=$f
}
if [ "$ACTION" = ssh ]; then load_keys; fi

require_cmd ssh
choose_ssh_target "Proxmox host" "${PVE_HOST:-}" "${PVE_SSH_PORT:-22}" "${PVE_SSH_USER:-root}"
info "using ${SSH_DEST}${SSH_PORT:+ port $SSH_PORT}"
ssh_run true 2>/dev/null || die "can't SSH to ${SSH_DEST}${SSH_PORT:+:$SSH_PORT} (host down, wrong port, or key not authorized)"
ssh_run 'command -v pct >/dev/null' 2>/dev/null || die "${SSH_DEST} isn't a Proxmox host (no pct)"

# ------------------------------------------------------------------ the container

pick_ct() {
  local rows=() labels=() id st nm n
  while read -r id st nm; do
    [[ $id =~ ^[0-9]+$ ]] || continue
    rows+=("$id"); labels+=("$(printf '%-6s %-9s %s' "$id" "$st" "$nm")")
  done <<EOF
$(ssh_run 'pct list' 2>/dev/null | awk 'NR > 1 { print $1, $2, $NF }')
EOF
  [ ${#rows[@]} -gt 0 ] || die "no containers on ${SSH_DEST}"
  choose n "Which container?" "${labels[@]}"
  VMID=${rows[$((n - 1))]}
}
[ -n "$VMID" ] || pick_ct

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
  [ -n "$CT_STATUS" ] || die "no container $VMID on ${SSH_DEST}"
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

WHAT=''
# ensure_running [CMD...] -> a stopped container is started, after showing
# CMD... (host commands that belong before the start) and pct start, and
# asking. Call host_state first.
ensure_running() {
  local c
  [ "$CT_STATUS" != running ] || return 0
  step "$WHAT is $CT_STATUS: it has to run to be changed inside"
  info "It will run:"
  for c in "$@" "pct start $VMID"; do info "  $c"; done
  confirm "Start $WHAT?" || { info "Nothing changed (unattended runs need --yes)."; exit 1; }
  for c in "$@" "pct start $VMID"; do ssh_run "$c" || die "'$c' failed on ${SSH_DEST}"; done
  wait_for_ct
  CT_STATUS=running
}

ct_state() { host_state; WHAT="container $VMID${CT_NAME:+ ($CT_NAME)}"; }

wait_for_ct() { wait_until 60 2 "$WHAT" ssh_run "pct exec $VMID -- true" || die "$WHAT didn't come up"; }

report_results() {
  result vmid "$VMID"
  result guest "ct/$VMID"
  [ -z "$DOCKER" ] || result docker "$DOCKER"
  [ -z "$ADDRESS" ] || result address "$ADDRESS"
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

# ------------------------------------------------------------------ actions

action_status() {
  ct_state
  step "Docker in $WHAT on ${SSH_DEST}"
  info "status: $CT_STATUS"
  info "unprivileged: $([ "$CT_UNPRIV" = 1 ] && echo yes || echo no)   features: ${CT_FEATURES:-(none)}"
  if [ "$CT_STATUS" != running ]; then info "(start it to look inside: h9g <host> ct/$VMID start)"; return 0; fi
  probe
  info "os: $OS_ID $OS_VERSION"
  info "docker: ${DOCKER:-not installed}"
  info "compose: ${COMPOSE:-not installed}"
  info "daemon: $([ "$SERVICE" = running ] && echo running || echo 'not running')"
  info "sshd: $SSHD"
  info "address: ${ADDRESS:-(none)}"
  report_results
}

action_install() {
  local want cmds=() reboot=0 c
  ct_state
  want=$(features_for_docker "$CT_FEATURES" "$CT_UNPRIV")
  [[ $want =~ ^[a-z]+=[A-Za-z0-9\;]+(,[a-z]+=[A-Za-z0-9\;]+)*$ ]] || die "can't read $WHAT's features: $CT_FEATURES"
  if [ "$CT_STATUS" != running ] && [ "$want" != "$CT_FEATURES" ]; then
    ensure_running "pct set $VMID --features $want"     # set before the start: no restart needed
    CT_FEATURES=$want
  fi
  ensure_running
  probe
  case "$OS_ID" in
    alpine) cmds=("apk add --no-cache docker docker-cli-compose" "rc-update add docker default" "rc-service docker start") ;;
    debian) cmds=("apt-get update" "DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io docker-compose" "systemctl enable --now docker") ;;
    ubuntu) cmds=("apt-get update" "DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io docker-compose-v2" "systemctl enable --now docker") ;;
    fedora) cmds=("dnf install -y moby-engine docker-compose" "systemctl enable --now docker") ;;
    *) die "$WHAT runs '${OS_ID:-unknown}': install supports alpine, debian, ubuntu and fedora" ;;
  esac
  if [ "$want" = "$CT_FEATURES" ] && [ -n "$DOCKER" ] && [ "$SERVICE" = running ]; then
    ok "Docker is already installed and running in $WHAT ($DOCKER): nothing to change"
    report_results; return 0
  fi

  step "Install Docker in $WHAT ($OS_ID $OS_VERSION) on ${SSH_DEST}"
  info "It will run:"
  if [ "$want" != "$CT_FEATURES" ]; then
    info "  pct set $VMID --features $want"
    reboot=1
    info "  pct reboot $VMID          (features apply on a restart)"
  fi
  info "  inside container $VMID:"
  for c in "${cmds[@]}"; do info "    $c"; done
  confirm "Install Docker in $WHAT?" || { info "Nothing changed (unattended runs need --yes)."; exit 1; }

  if [ "$reboot" = 1 ]; then
    ssh_run "pct set $VMID --features $want" || die "pct set failed: nothing else was changed"
    ssh_run "pct reboot $VMID" || die "the features are set but $WHAT didn't restart (h9g <host> ct/$VMID reboot)"
    wait_for_ct
  fi
  inside install "${cmds[@]}" || die "the install failed in $WHAT (above)"
  probe
  [ -n "$DOCKER" ] || die "docker isn't there after the install"
  if [ "$SERVICE" = running ]; then ok "Docker is running in $WHAT: $DOCKER${COMPOSE:+, compose $COMPOSE}"
  else warn "Docker is installed in $WHAT but the daemon doesn't answer yet ($DOCKER)"; fi
  report_results
}

action_ssh() {
  ct_state
  ensure_running
  probe
  local cmds=() k c
  case "$OS_ID" in
    alpine) cmds=("apk add --no-cache openssh" "rc-update add sshd default" "rc-service sshd start") ;;
    debian|ubuntu) cmds=("apt-get update" "DEBIAN_FRONTEND=noninteractive apt-get install -y openssh-server" "systemctl enable --now ssh") ;;
    fedora) cmds=("dnf install -y openssh-server" "systemctl enable --now sshd") ;;
    *) die "$WHAT runs '${OS_ID:-unknown}': ssh supports alpine, debian, ubuntu and fedora" ;;
  esac
  [ "$SSHD" = no ] || cmds=()
  cmds+=("mkdir -p /root/.ssh" "chmod 700 /root/.ssh" "touch /root/.ssh/authorized_keys")
  for k in "${KEYS[@]}"; do cmds+=("grep -qxF '$k' /root/.ssh/authorized_keys || echo '$k' >> /root/.ssh/authorized_keys"); done
  cmds+=("chmod 600 /root/.ssh/authorized_keys")

  step "ssh access to $WHAT for the key(s) in $SSH_KEY"
  info "It will run, inside container $VMID:"
  for c in "${cmds[@]}"; do info "  $c"; done
  confirm "Set up ssh in $WHAT?" || { info "Nothing changed (unattended runs need --yes)."; exit 1; }
  inside ssh "${cmds[@]}" || die "the ssh setup failed in $WHAT (above)"
  probe
  ok "root can log in to $WHAT with that key${ADDRESS:+: ssh root@$ADDRESS}"
  result ssh-user root
  report_results
}

action_menu "$ACTION" status
