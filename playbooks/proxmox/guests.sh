#!/usr/bin/env bash
# @name: Proxmox guest power
# @description: Start, stop, restart or stop-start a VM or container on a Proxmox VE host
# @kind: guests
# @hidden: true
# @flags: [--list] [--kind ct|vm] [--vmid ID] [--action start|stop|restart|stop-start|force-stop|force-restart|describe|logs|shell|list|edit|raw] [--lines N] [--follow] [--timeout S] [--force] [--hostname NAME] [--name NAME] [--sockets N] [--cores N] [--cpu TYPE] [--cpulimit N] [--memory MIB] [--swap MIB] [--balloon MIB] [--onboot yes|no] [--startup SPEC] [--notes TEXT] [--protection yes|no] [--features SPEC] [--boot SPEC] [--agent SPEC] [--ciuser USER] [--tag NAME]... [--net N:SPEC]... [--mp N:SPEC]... [--ipconfig N:SPEC]... [--resize DISK=SIZE]... [--then-restart] [--drop] [--values] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks: edit=hostname:new name:new sockets cores cpu cpulimit memory swap balloon onboot startup notes protection features boot agent ciuser tag net mp ipconfig resize then-restart drop
# @values: edit
# @terminal: raw
# @tags: proxmox, pve, vm, container, lxc, qemu, start, stop, restart, reboot, power
#
# Changes guest state, so it always asks before acting. It asks which host
# (configured PVE_HOST, a host from a list, or an ssh config alias), which
# guest (VMs and containers with their status), and which action; only the
# actions that fit the guest's status are offered.
#
# Actions:
#   start        start a stopped guest
#   stop         graceful shutdown (ACPI / init), waiting up to --timeout seconds
#   restart      reboot inside the guest (qm/pct reboot)
#   stop-start   graceful shutdown, then start: a full power cycle that
#                applies pending config changes, unlike restart
#   force-stop   hard power-off (like pulling the plug); last resort
#   force-restart  hard power-off, then start
#   describe     show the guest's config and pending changes (read-only)
#   logs         a container's journal or syslog (--lines N, --follow); read-only
#   shell        a shell in a container (pct enter), a VM's serial console
#   list         the guests, by VMID (read-only)
#   edit         change its settings, starting from what they are now
#                (pct/qm set and resize; STANDARD.md §7.8). Containers:
#                --hostname --cores --cpulimit --memory --swap (MiB) --onboot
#                --startup --notes --protection --features, and lists
#                --tag NAME, --net N:SPEC, --mp N:SPEC (removing one needs --drop),
#                --resize DISK=SIZE (rootfs=20G; disks only grow). VMs: --name
#                --sockets --cores --cpu --memory --balloon --onboot --startup
#                --notes --protection --boot --agent --ciuser, --tag NAME,
#                --net N:SPEC, --ipconfig N:SPEC, --resize (scsi0=40G). An
#                empty value removes a setting. --notes is the Notes panel
#                (Proxmox's description): \n is a line break, \\ a backslash.
#                --tag is given once per tag; the tags given replace them all
#                (--tag '' removes every tag). Changes Proxmox keeps pending
#                until a restart are listed; --then-restart shuts it down and
#                starts it, otherwise it only asks (default no). --values
#                prints what it has now
#   raw          its config file in $EDITOR (checked, diffed and confirmed;
#                the old one kept in ~/.homelab on the host); needs a terminal
#
# --kind ct|vm only offers (and only accepts) containers or VMs. Hidden from
# help and the live view's p: the guest verbs (`h9g <host> vm/101 shutdown`) and the live view run it.
#
# --list prints every guest as tab-separated fields (read-only, for
# `h9g <host> guests`): kind id status name host cpu% mem maxmem uptime tags,
# after a "#host<TAB>hostname" line.
#
# If a graceful shutdown times out it asks whether to force-stop; unattended
# runs only do that with --force. Unattended runs need --vmid, --action and
# --yes; without --yes nothing is changed.

set -euo pipefail
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../.." && pwd)/lib}
# shellcheck source=../../lib/common.sh
source "$LIB/common.sh"
# shellcheck source=../../lib/edit.sh
source "$LIB/edit.sh"

VMID='' KIND_ONLY='' ACTION='' TIMEOUT=${PVE_SHUTDOWN_TIMEOUT:-180} FORCE=0 LIST=0 LINES=100 FOLLOW=0
VALUES=0 DROP=0 THEN_RESTART=0
# shellcheck disable=SC2034  # TARGET_* are read by choose_ssh_target
while [ $# -gt 0 ]; do
  case "$1" in
    --vmid) need_value "$@"; shift; VMID=$1 ;;
    --kind) need_value "$@"; shift; KIND_ONLY=$1 ;;
    --action) need_value "$@"; shift; ACTION=$1 ;;
    --timeout) need_value "$@"; shift; TIMEOUT=$1 ;;
    --force) FORCE=1 ;;
    --lines) need_value "$@"; shift; LINES=$1 ;;
    --follow|-f) FOLLOW=1 ;;
    --list) LIST=1 ;;
    --hostname|--name|--sockets|--cores|--cpu|--cpulimit|--memory|--swap|--balloon|--onboot|--startup|--notes|\
--tag|--protection|--features|--boot|--agent|--ciuser|--net|--mp|--ipconfig|--resize)
      need_arg "$@"; edit_flag "${1#--}" "$2"; shift ;;
    --values) VALUES=1 ;;
    --drop) DROP=1 ;;
    --then-restart) THEN_RESTART=1 ;;
    --host) need_value "$@"; shift; TARGET_HOST=$1 ;;
    --port) need_value "$@"; shift; TARGET_PORT=$1 ;;
    --user) need_value "$@"; shift; TARGET_USER=$1 ;;
    --ssh-alias) need_value "$@"; shift; TARGET_ALIAS=$1 ;;
    --yes|-y) export HOMELAB_ASSUME_YES=1 ;;
    -h|--help) show_help "$0"; exit 0 ;;
    *) usage_error "unknown argument: $1 (try --help)" ;;
  esac
  shift
done
case "$VMID" in *[!0-9]*) usage_error "--vmid must be a number: $VMID" ;; esac
case "$TIMEOUT" in ''|*[!0-9]*) usage_error "--timeout must be a number of seconds: $TIMEOUT" ;; esac
case "$ACTION" in
  ''|start|stop|restart|stop-start|force-stop|force-restart|describe|logs|shell|list|edit|raw) ;;
  *) usage_error "unknown action '$ACTION' (start stop restart stop-start force-stop force-restart describe logs shell list edit raw)" ;;
esac
case "$KIND_ONLY" in ''|ct|vm) ;; *) usage_error "--kind must be ct or vm: $KIND_ONLY" ;; esac
case "$LINES" in ''|*[!0-9]*) usage_error "--lines must be a number: $LINES" ;;
esac
if [ "$LIST" = 0 ] && [ "$ACTION" != list ] && ! is_interactive && { [ -z "$VMID" ] || [ -z "$ACTION" ]; }; then
  usage_error "this playbook changes guests: without a terminal pass --vmid, --action and --yes"
fi
require_cmd ssh

choose_ssh_target "Proxmox host" "${PVE_HOST:-}" "${PVE_SSH_PORT:-22}" "${PVE_SSH_USER:-root}"
[ "$LIST" = 1 ] || [ "$ACTION" = list ] || info "using ${SSH_DEST}${SSH_PORT:+ port $SSH_PORT}"
ssh_run true 2>/dev/null || die "can't SSH to ${SSH_DEST}${SSH_PORT:+:$SSH_PORT} (host down, wrong port, or key not authorized)"
ssh_run 'command -v qm >/dev/null && command -v pct >/dev/null' 2>/dev/null \
  || die "${SSH_DEST} isn't a Proxmox host (no qm/pct)"

# ------------------------------------------------------------------ guests

# list_guests -> "kind|vmid|status|name" lines (kind: vm or ct), by VMID.
list_guests() {
  ssh_script <<'REMOTE'
{ qm list 2>/dev/null | awk 'NR > 1 { print "vm|" $1 "|" $3 "|" $2 }'
  pct list 2>/dev/null | awk 'NR > 1 { print "ct|" $1 "|" $2 "|" $NF }'
} | sort -t'|' -k2,2n
REMOTE
}

# kind_guests -> list_guests, only --kind's kind.
kind_guests() { list_guests | awk -F'|' -v k="$KIND_ONLY" 'k == "" || $1 == k'; }

kind_word() { case "$1" in vm) echo VM ;; ct) echo container ;; *) echo guest ;; esac; }

# machine_list -> the --list format (see the header).
machine_list() {
  ssh_script <<'REMOTE'
h=$(hostname)
printf '#host\t%s\n' "$h"
if command -v pvesh >/dev/null 2>&1 && command -v perl >/dev/null 2>&1; then
  out=$(pvesh get /cluster/resources --type vm --output-format json 2>/dev/null | perl -MJSON::PP -e '
    local $/; my $d = decode_json(<STDIN>);
    for my $r (sort { $a->{vmid} <=> $b->{vmid} } @$d) {
      next if $r->{template};
      my @f = ($r->{type} eq "lxc" ? "ct" : "vm", $r->{vmid}, $r->{status} // "", $r->{name} // "",
               $r->{node} // "", sprintf("%.1f", ($r->{cpu} // 0) * 100), $r->{mem} // 0,
               $r->{maxmem} // 0, $r->{uptime} // 0, $r->{tags} // "");
      s/[\t\r\n]/ /g for @f;
      print join("\t", @f), "\n";
    }') && { [ -n "$out" ] && printf '%s\n' "$out"; exit 0; }
fi
qm list 2>/dev/null | awk -v h="$h" 'NR > 1 { printf "vm\t%s\t%s\t%s\t%s\t\t\t\t\t\n", $1, $3, $2, h }'
pct list 2>/dev/null | awk -v h="$h" 'NR > 1 { printf "ct\t%s\t%s\t%s\t%s\t\t\t\t\t\n", $1, $2, $NF, h }'
REMOTE
}

if [ "$LIST" = 1 ]; then machine_list; exit 0; fi
if [ "$ACTION" = list ]; then
  printf '%-6s %-10s %-9s %s\n' VMID KIND STATUS NAME
  kind_guests | while IFS='|' read -r k id st nm; do printf '%-6s %-10s %-9s %s\n' "$id" "$(kind_word "$k")" "$st" "$nm"; done
  exit 0
fi

KIND='' STATUS='' NAME='' TOOL='' WHAT=''

guest_status() { ssh_run "$TOOL status $VMID" | awk '{ print $2 }'; }

pick_guest() {
  local rows=() labels=() line k id st nm pick kind_label
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    rows+=("$line")
    IFS='|' read -r k id st nm <<<"$line"
    if [ "$k" = vm ]; then kind_label=VM; else kind_label=container; fi
    labels+=("$(printf '%-6s %-10s %-9s %s' "$id" "$kind_label" "$st" "$nm")")
  done <<GUESTS
$(kind_guests)
GUESTS
  [ ${#rows[@]} -gt 0 ] || die "no $(kind_word "$KIND_ONLY")s on ${SSH_DEST}"
  if [ -n "$VMID" ]; then
    for line in "${rows[@]}"; do
      IFS='|' read -r k id st nm <<<"$line"
      if [ "$id" = "$VMID" ]; then KIND=$k STATUS=$st NAME=$nm; return 0; fi
    done
    if [ -n "$KIND_ONLY" ] && list_guests | grep -q "^[a-z]*|$VMID|"; then
      die "$VMID isn't a $(kind_word "$KIND_ONLY") (try: h9g <host> $([ "$KIND_ONLY" = ct ] && echo vm || echo ct) ... $VMID)"
    fi
    die "no $(kind_word "$KIND_ONLY") $VMID on ${SSH_DEST}"
  fi
  choose pick "Which $(kind_word "$KIND_ONLY")?" "${labels[@]}"
  IFS='|' read -r KIND VMID STATUS NAME <<<"${rows[$((pick - 1))]}"
}

# ------------------------------------------------------------------ actions

run_tool() { ssh_run "$TOOL $1 $VMID"; }

shutdown_guest() { # -> 0 once stopped
  info "Shutting down (waiting up to ${TIMEOUT}s)..."
  if ssh_run "$TOOL shutdown $VMID --timeout $TIMEOUT" && [ "$(guest_status)" = stopped ]; then
    ok "$WHAT is stopped"; return 0
  fi
  warn "$WHAT didn't shut down within ${TIMEOUT}s"
  if [ "$FORCE" = 1 ] || { is_interactive && confirm "Force-stop it (hard power-off)?"; }; then
    if run_tool stop; then ok "$WHAT force-stopped"; return 0; fi
  fi
  error "$WHAT is still $(guest_status)"
  return 1
}

do_action() {
  case "$1" in
    start)      run_tool start && ok "$WHAT started" ;;
    stop)       shutdown_guest ;;
    restart)    run_tool reboot && ok "$WHAT restarted" ;;
    stop-start) shutdown_guest && run_tool start && ok "$WHAT started again" ;;
    force-stop) run_tool stop && ok "$WHAT force-stopped" ;;
    force-restart) run_tool stop && run_tool start && ok "$WHAT force-stopped and started" ;;
    describe)
      step "$WHAT on ${SSH_DEST}: config"
      ssh_run "$TOOL config $VMID"
      step "Pending changes (applied by stop-start)"
      ssh_run "$TOOL pending $VMID 2>/dev/null | grep -E '^(new|del|cur)' | grep -vE '^cur ' || echo '(none)'" ;;
  esac
}

# ------------------------------------------------------------------ edits (STANDARD.md §7.8)

PVE_ARGS=()
pve_fetch() {
  edit_dir
  ssh_run "$TOOL config $VMID" >"$EDIT_DIR/config" || die "can't read $WHAT's config"
  PVE_ARGS=(--config "$EDIT_DIR/config" --vmid "$VMID")
}

# offer_restart -> after an edit Proxmox keeps pending: shutdown and start,
# only when asked (--then-restart, or y at the prompt).
offer_restart() {
  [ "$EDIT_PENDING" = 1 ] && [ "$(guest_status)" = running ] || return 0
  if [ "$THEN_RESTART" = 1 ] || { is_interactive && confirm "Shut $WHAT down and start it again now, so they apply?"; }; then
    shutdown_guest && run_tool start && ok "$WHAT started again"
  else
    info "They apply when $WHAT next starts (stop-start, or --then-restart)."
  fi
}

pve_edit() {
  pve_fetch
  if [ "$VALUES" = 1 ]; then edit_values "$KIND" "${PVE_ARGS[@]}"; return 0; fi
  edit_has_fields || edit_ask "$KIND" "${PVE_ARGS[@]}"
  edit_has_fields || { info "Nothing changed."; return 0; }
  if [ "$DROP" = 1 ]; then edit_apply "$KIND" "Edit $WHAT on ${SSH_DEST}" "${PVE_ARGS[@]}" --drop
  else edit_apply "$KIND" "Edit $WHAT on ${SSH_DEST}" "${PVE_ARGS[@]}"; fi
  offer_restart
}

# conf_ok FILE -> 0 when every line is a comment, `key: value`, a [section] or empty.
conf_ok() {
  awk '!/^(#.*|\[[^]]+\]|[a-z][a-z0-9_-]*: .*|)$/ { printf "    line %d: %s\n", NR, $0; bad = 1 } END { exit bad }' "$1"
}

pve_raw() {
  local conf
  if [ "$KIND" = vm ]; then conf=/etc/pve/qemu-server/$VMID.conf; else conf=/etc/pve/lxc/$VMID.conf; fi
  edit_dir
  ssh_run "cat '$conf'" >"$EDIT_DIR/config" || die "can't read $conf (is $WHAT on this host?)"
  edit_text "$EDIT_DIR/config" conf_ok || exit 0
  ssh_run "mkdir -p ~/.homelab && cp '$conf' ~/.homelab/$VMID.conf" || die "couldn't keep the old config: nothing changed"
  ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new \
      ${SSH_PORT:+-p "$SSH_PORT"} "$SSH_DEST" "cat > '$conf'" <"$EDIT_DIR/config.new" || die "couldn't write $conf"
  if ! ssh_run "$TOOL config $VMID >/dev/null"; then
    ssh_run "cp ~/.homelab/$VMID.conf '$conf'"
    die "$TOOL rejected it (above): the old config is back"
  fi
  ok "saved $conf (the old one is ~/.homelab/$VMID.conf on ${SSH_DEST})"
}

pick_guest
if [ "$KIND" = vm ]; then TOOL=qm WHAT="VM $VMID ($NAME)"; else TOOL=pct WHAT="container $VMID ($NAME)"; fi
[ "$VALUES" = 1 ] || info "$WHAT is $STATUS"

if [ "$ACTION" = edit ]; then pve_edit; exit 0; fi
if [ "$ACTION" = raw ]; then pve_raw; exit 0; fi

if [ "$ACTION" = describe ]; then do_action describe; exit 0; fi
if [ "$ACTION" = shell ]; then
  [ "$STATUS" = running ] || die "$WHAT isn't running"
  if [ "$KIND" = ct ]; then
    info "entering $WHAT (exit or Ctrl-D to come back)"; ssh_shell "pct enter $VMID"
  else
    info "serial console of $WHAT (Ctrl-O to come back; needs a serial port in the VM)"; ssh_shell "qm terminal $VMID"
  fi
  exit $?
fi
if [ "$ACTION" = logs ]; then
  [ "$KIND" = ct ] || die "VMs have no log over SSH: h9g <host> $VMID shell (serial console), or ssh into the VM"
  [ "$STATUS" = running ] || die "$WHAT isn't running"
  src="if command -v journalctl >/dev/null 2>&1; then journalctl --no-pager"
  if [ "$FOLLOW" = 1 ]; then
    info "Following; Ctrl-C to stop."
    on_interrupt_return ssh_run "pct exec $VMID -- sh -c '$src -n 20 -f; else tail -n 20 -f /var/log/syslog /var/log/messages 2>/dev/null; fi'" || true
  else
    ssh_run "pct exec $VMID -- sh -c '$src -n $LINES; else tail -n $LINES /var/log/syslog /var/log/messages 2>/dev/null; fi'"
  fi
  exit 0
fi

# Only the actions that fit the status.
if [ "$STATUS" = running ]; then
  ids=(stop restart stop-start force-stop force-restart)
  labels=("stop (graceful shutdown)" "restart (reboot inside the guest)"
          "stop-start (shut down, then start)" "force stop (hard power-off)" "reset (hard power-off, then start)")
else
  ids=(start)
  labels=("start")
fi
if [ -z "$ACTION" ]; then
  choose pick "What should happen to $WHAT?" "${labels[@]}" "nothing"
  if [ "$pick" -gt ${#ids[@]} ]; then info "Nothing changed."; exit 0; fi
  ACTION=${ids[$((pick - 1))]}
else
  fits=0
  for i in "${ids[@]}"; do [ "$i" = "$ACTION" ] && fits=1; done
  [ "$fits" = 1 ] || die "can't $ACTION $WHAT: it is $STATUS"
fi

step "$ACTION: $WHAT on ${SSH_DEST}"
if ! confirm "Run '$ACTION' on $WHAT (${SSH_DEST})?"; then
  info "Nothing changed (unattended runs need --yes)."
  exit 1
fi
do_action "$ACTION"
info "$WHAT is now $(guest_status)"
