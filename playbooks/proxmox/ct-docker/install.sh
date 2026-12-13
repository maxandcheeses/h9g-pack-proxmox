#!/usr/bin/env bash
# @name: Install Docker in a container
# @description: Install Docker in a container
# @flags: [--vmid ID] [--ssh-key FILE] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks: vmid
# @guests: ct
# @results: vmid, guest, docker, address, ssh-user
# @settings: PVE_HOST PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 20
#
# h9g <host> ct-docker install
#
# Install Docker and Compose from the distribution's packages
# (Alpine: docker docker-cli-compose; Debian: docker.io
# docker-compose; Ubuntu: docker.io docker-compose-v2; Fedora:
# moby-engine docker-compose) and start it at boot. Docker in
# LXC needs the nesting feature (and keyctl when unprivileged):
# when they're missing the plan sets them, and restarts a
# running container so they apply
#
# It shows the exact commands and asks first; --yes skips that (unattended runs need it).

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='install'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"

run() {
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
run
