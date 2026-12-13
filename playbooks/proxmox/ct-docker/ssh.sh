#!/usr/bin/env bash
# @name: Install sshd and authorize your key
# @description: Install sshd and authorize your key
# @flags: [--vmid ID] [--ssh-key FILE] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks: vmid ssh-key
# @guests: ct
# @results: vmid, guest, docker, address, ssh-user
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 30
#
# h9g <host> ct-docker ssh
#
# Install an ssh server and authorize your public key for root,
# so h9g (and a chain's next step) can reach it as a
# host: --ssh-key FILE [~/.ssh/id_ed25519.pub, id_ecdsa.pub or
# id_rsa.pub, the first that exists]
#
# It shows the exact commands and asks first; --yes skips that (unattended runs need it).

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='ssh'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"

run() {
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
run
