#!/usr/bin/env bash
# ct-docker install: Docker and Compose from the distribution's packages,
# started at boot. Docker in LXC needs nesting (and keyctl when
# unprivileged): set before a start, or with a restart when it runs.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
ct_state
want=$(features_for_docker "$CT_FEATURES" "$CT_UNPRIV")
[[ $want =~ ^[a-z]+=[A-Za-z0-9\;]+(,[a-z]+=[A-Za-z0-9\;]+)*$ ]] || die "can't read $WHAT's features: $CT_FEATURES"
if [ "$want" != "$CT_FEATURES" ]; then
  START_CMDS+=("pct set $VMID --features $want")
  if [ "$CT_STATUS" = running ]; then START_CMDS+=("pct reboot $VMID"); else START_CMDS+=("pct start $VMID"); fi
elif [ "$CT_STATUS" != running ]; then
  START_CMDS+=("pct start $VMID")
fi
os=''
if [ "$CT_STATUS" = running ]; then
  probe; os=$OS_ID
  if [ "$want" = "$CT_FEATURES" ] && [ -n "$DOCKER" ] && [ "$SERVICE" = running ]; then
    report_results
    h9g_nothing "Nothing to change: Docker is installed and running in $WHAT ($DOCKER)."
  fi
else
  os=$(ssh_run "pct config $VMID" 2>/dev/null | awk -F': ' '$1 == "ostype" { print $2 }') || true   # alpine, debian, ...
fi
# shellcheck disable=SC2034  # INSIDE is read by plan_or_apply (_lib.sh)
case "$os" in
  alpine) INSIDE=("apk add --no-cache docker docker-cli-compose" "rc-update add docker default" "rc-service docker start") ;;
  debian) INSIDE=("apt-get update" "DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io docker-compose" "systemctl enable --now docker") ;;
  ubuntu) INSIDE=("apt-get update" "DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io docker-compose-v2" "systemctl enable --now docker") ;;
  fedora) INSIDE=("dnf install -y moby-engine docker-compose" "systemctl enable --now docker") ;;
  *) h9g_refuse "$WHAT runs '${os:-unknown}': install supports alpine, debian, ubuntu and fedora" ;;
esac
plan_or_apply "Install Docker in $WHAT ($os) on ${SSH_DEST}" install
probe
[ -n "$DOCKER" ] || die "docker isn't there after the install"
if [ "$SERVICE" = running ]; then ok "Docker is running in $WHAT: $DOCKER${COMPOSE:+, compose $COMPOSE}"
else warn "Docker is installed in $WHAT but the daemon doesn't answer yet ($DOCKER)"; fi
report_results
