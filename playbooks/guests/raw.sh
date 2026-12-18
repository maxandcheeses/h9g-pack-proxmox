#!/usr/bin/env bash
# guests raw (playbook.json says what it takes): its config file in $EDITOR,
# checked, diffed and confirmed; the old one is kept in ~/.homelab on the host.
set -euo pipefail
# shellcheck source=../../lib/pve.sh
source "$(dirname "$0")/../../lib/pve.sh"
if [ "$KIND" = vm ]; then conf=/etc/pve/qemu-server/$VMID.conf; else conf=/etc/pve/lxc/$VMID.conf; fi
if h9g_planning; then
  echo "Opens $conf in your editor; it is checked and the diff shown before it is saved, and $TOOL must accept it."
  h9g_plan "write $conf (the old one kept as ~/.homelab/$VMID.conf on ${SSH_DEST})"
  exit 0
fi
[ -t 0 ] && [ -t 1 ] || h9g_refuse "raw opens an editor: it needs a terminal"
edit_dir
ssh_run "cat '$conf'" >"$EDIT_DIR/config" || die "can't read $conf (is $WHAT on this host?)"
edit_text "$EDIT_DIR/config" conf_ok || exit 0
ssh_run "mkdir -p ~/.homelab && cp '$conf' ~/.homelab/$VMID.conf" || die "couldn't keep the old config: nothing changed"
ssh_pipe "cat > '$conf'" <"$EDIT_DIR/config.new" || die "couldn't write $conf"
if ! ssh_run "$TOOL config $VMID >/dev/null"; then
  ssh_run "cp ~/.homelab/$VMID.conf '$conf'"
  die "$TOOL rejected it (above): the old config is back"
fi
ok "saved $conf (the old one is ~/.homelab/$VMID.conf on ${SSH_DEST})"
