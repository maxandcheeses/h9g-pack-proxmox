# shellcheck shell=bash
# shellcheck disable=SC2034  # its variables are read by the actions
# What the guest verbs share: lib/, the flags (each takes those its @flags
# lists: flag_ok), the connection, picking the guest, and the power and edit
# helpers. Sourced by every action after it sets ACTION.
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../../.." && pwd)/lib}
# shellcheck source=../../../lib/common.sh
source "$LIB/common.sh"
# shellcheck source=../../../lib/edit.sh
source "$LIB/edit.sh"

VMID='' KIND_ONLY='' ACTION=${ACTION:-} TIMEOUT=${PVE_SHUTDOWN_TIMEOUT:-180} FORCE=0 LIST=0 LINES=100 FOLLOW=0
VALUES=0 DROP=0 THEN_RESTART=0
# shellcheck disable=SC2034  # TARGET_* are read by choose_ssh_target
while [ $# -gt 0 ]; do
  flag_ok "$1" || usage_error "unknown argument: $1 (try --help)"
  case "$1" in
    --vmid) need_value "$@"; shift; VMID=$1 ;;
    --kind) need_value "$@"; shift; KIND_ONLY=$1 ;;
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
case "$KIND_ONLY" in ''|ct|vm) ;; *) usage_error "--kind must be ct or vm: $KIND_ONLY" ;; esac
case "$LINES" in ''|*[!0-9]*) usage_error "--lines must be a number: $LINES" ;;
esac
if [ "$ACTION" != list ] && ! is_interactive && [ -z "$VMID" ]; then
  usage_error "which guest? without a terminal pass --vmid ID"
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

# guest -> picks the guest (--vmid, or asks), and its tool and name.
guest() {
  pick_guest
  if [ "$KIND" = vm ]; then TOOL=qm WHAT="VM $VMID ($NAME)"; else TOOL=pct WHAT="container $VMID ($NAME)"; fi
  [ "$VALUES" = 1 ] || info "$WHAT is $STATUS"
}

# power ACTION -> a power action, only if it fits the guest's status
# (start a stopped one; stop or restart a running one). Confirms first.
power() {
  local ids i fits=0
  guest
  if [ "$STATUS" = running ]; then ids=(stop restart stop-start force-stop force-restart); else ids=(start); fi
  for i in "${ids[@]}"; do [ "$i" = "$1" ] && fits=1; done
  [ "$fits" = 1 ] || die "can't $1 $WHAT: it is $STATUS"
  step "$1: $WHAT on ${SSH_DEST}"
  if ! confirm "Run '$1' on $WHAT (${SSH_DEST})?"; then
    info "Nothing changed (unattended runs need --yes)."
    exit 1
  fi
  do_action "$1"
  info "$WHAT is now $(guest_status)"
}
