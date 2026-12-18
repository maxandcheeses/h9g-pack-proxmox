#!/usr/bin/env bash
# ct-docker ssh: an ssh server in the container, and your public key
# authorized for root, so h9g can reach it as a host.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
load_keys
ct_state
[ "$CT_STATUS" = running ] || START_CMDS+=("pct start $VMID")
os='' have_sshd=no
if [ "$CT_STATUS" = running ]; then probe; os=$OS_ID; have_sshd=$SSHD
else os=$(ssh_run "pct config $VMID" 2>/dev/null | awk -F': ' '$1 == "ostype" { print $2 }') || true; fi
case "$os" in
  alpine) INSIDE=("apk add --no-cache openssh" "rc-update add sshd default" "rc-service sshd start") ;;
  debian|ubuntu) INSIDE=("apt-get update" "DEBIAN_FRONTEND=noninteractive apt-get install -y openssh-server" "systemctl enable --now ssh") ;;
  fedora) INSIDE=("dnf install -y openssh-server" "systemctl enable --now sshd") ;;
  *) h9g_refuse "$WHAT runs '${os:-unknown}': ssh supports alpine, debian, ubuntu and fedora" ;;
esac
if [ "$have_sshd" = yes ]; then
  INSIDE=()
  have=$(printf 'cat /root/.ssh/authorized_keys 2>/dev/null || true\n' | inside_script keys 2>/dev/null) || true
  missing=0
  for k in "${KEYS[@]}"; do printf '%s\n' "$have" | grep -qxF "$k" || missing=1; done
  if [ "$missing" = 0 ]; then
    h9g_result ssh-user root
    report_results
    h9g_nothing "Nothing to change: sshd runs in $WHAT and the key(s) in $SSH_KEY are authorized for root."
  fi
fi
INSIDE+=("mkdir -p /root/.ssh" "chmod 700 /root/.ssh" "touch /root/.ssh/authorized_keys")
for k in "${KEYS[@]}"; do INSIDE+=("grep -qxF '$k' /root/.ssh/authorized_keys || echo '$k' >> /root/.ssh/authorized_keys"); done
INSIDE+=("chmod 600 /root/.ssh/authorized_keys")
plan_or_apply "ssh access to $WHAT for the key(s) in $SSH_KEY" ssh
probe
ok "root can log in to $WHAT with that key${ADDRESS:+: ssh root@$ADDRESS}"
h9g_result ssh-user root
report_results
