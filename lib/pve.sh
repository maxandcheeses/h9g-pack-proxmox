# shellcheck shell=bash
# shellcheck disable=SC2034  # VMID, KIND, TOOL, TYPE, NODE, NAME, STATUS and WHAT are read by the actions
# What the guests playbook's actions share (docs/STANDARD.md §7.1, §15):
# h9g's lib/ (common, h9g, edit), the connection to the Proxmox host, and on
# a row its guest (H9G_TARGET, a VMID), which must exist. Its kind comes from
# the host (a bare VMID has none); H9G_ROW_KIND, when given, must agree. An
# action on the host sets PVE_ON=list first.
LIB=${HOMELAB_LIB:-$(cd "$(dirname "$0")/../.." && pwd)/lib}
# shellcheck source=/dev/null
source "$LIB/common.sh"
# shellcheck source=/dev/null
source "$LIB/h9g.sh"
# shellcheck source=/dev/null
source "$LIB/edit.sh"
# shellcheck disable=SC2034  # read by lib/edit.sh
EDIT_PY=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pveedit.py   # this pack's edit plans
require_cmd ssh

# stop_timeout -> seconds a clean shutdown waits: --timeout, else
# PVE_SHUTDOWN_TIMEOUT, else 180.
stop_timeout() {
  local t=${H9G_IN_TIMEOUT:-${PVE_SHUTDOWN_TIMEOUT:-180}}
  case "$t" in ''|*[!0-9]*) h9g_refuse "the shutdown timeout must be a number of seconds: $t" ;; esac
  printf '%s' "$t"
}

# Over the host's API (docs/STANDARD.md §16: H9G_VIA=api, the actions whose
# `uses` names it): no ssh; the guest from /cluster/resources (NODE: where it runs).
if [ "${H9G_VIA:-ssh}" = api ]; then
  # shellcheck source=pveapi.sh
  source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pveapi.sh"
  SSH_DEST="the API at ${TARGET_API_URL:-?}"
  [ "${PVE_ON:-}" != list ] || return 0
  VMID=${H9G_TARGET:-}
  [ -n "$VMID" ] || h9g_refuse "which guest? run it on a row (a VMID)"
  case "$VMID" in *[!0-9]*) h9g_refuse "not a Proxmox VMID: $VMID" ;; esac
  found=$(pve_api_guest "$VMID") || die "can't ask ${SSH_DEST} for its guests"
  [ -n "$found" ] || h9g_refuse "no guest $VMID on ${SSH_DEST}"
  read -r NODE KIND STATUS NAME <<<"$found"
  NAME=${NAME//_/ }
  if [ -n "${H9G_ROW_KIND:-}" ] && [ "$H9G_ROW_KIND" != "$KIND" ]; then
    h9g_refuse "$VMID is a $([ "$KIND" = ct ] && echo container || echo VM), not a $([ "$H9G_ROW_KIND" = ct ] && echo container || echo VM): $KIND/$VMID"
  fi
  if [ "$KIND" = vm ]; then TYPE=qemu WHAT="VM $VMID${NAME:+ ($NAME)}"; else TYPE=lxc WHAT="container $VMID${NAME:+ ($NAME)}"; fi
  state() { pve_api_guest "$VMID" | awk '{ print $3 }'; }
  return 0
fi
choose_ssh_target "Proxmox host" "${PVE_HOST:-}" "${PVE_SSH_PORT:-22}" "${PVE_SSH_USER:-root}"

# pve_list_script -> a remote sh script: a `host NAME` line, then a row per
# guest: KIND ID STATUS NAME HOST CPU MEM MAXMEM UPTIME INFO ADDRESSES (the
# cluster's, from pvesh when it has perl; else this host's from qm/pct list).
# ADDRESSES: a running VM's IPv4 addresses on this host, from its guest agent
# (3 seconds at most each; none without the agent).
pve_list_script() {
  cat <<'REMOTE'
h=$(hostname)
printf 'host\t%s\n' "$h"
t=''; ! command -v timeout >/dev/null 2>&1 || t='timeout 3'
rows() {
if command -v pvesh >/dev/null 2>&1 && command -v perl >/dev/null 2>&1; then
  out=$(pvesh get /cluster/resources --type vm --output-format json 2>/dev/null | perl -MJSON::PP -e '
    local $/; my $d = decode_json(<STDIN>);
    for my $r (sort { $a->{vmid} <=> $b->{vmid} } @$d) {
      next if $r->{template};
      my @f = ($r->{type} eq "lxc" ? "ct" : "vm", $r->{vmid}, $r->{status} // "", $r->{name} // "",
               $r->{node} // "", sprintf("%.1f", ($r->{cpu} // 0) * 100), $r->{mem} // 0,
               $r->{maxmem} // 0, $r->{uptime} // 0, $r->{tags} // "");
      s/[\t\r\n]/ /g for @f;
      print join("\t", "row", @f), "\n";
    }') && [ -n "$out" ] && { printf '%s\n' "$out"; return 0; }
fi
qm list 2>/dev/null | awk -v h="$h" 'NR > 1 { printf "row\tvm\t%s\t%s\t%s\t%s\t\t\t\t\t\n", $1, $3, $2, h }'
pct list 2>/dev/null | awk -v h="$h" 'NR > 1 { printf "row\tct\t%s\t%s\t%s\t%s\t\t\t\t\t\n", $1, $2, $NF, h }'
}
rows | awk -F'\t' -v OFS='\t' -v h="$h" -v t="$t" '
  $1 == "row" {
    a = ""
    if ($2 == "vm" && $4 == "running" && $6 == h && $3 ~ /^[0-9]+$/) {
      buf = ""; cmd = t " qm guest cmd " $3 " network-get-interfaces 2>/dev/null"
      while ((cmd | getline line) > 0) buf = buf line
      close(cmd)
      while (match(buf, /"ip-address" *: *"[0-9.]+"/)) {
        s = substr(buf, RSTART, RLENGTH); buf = substr(buf, RSTART + RLENGTH)
        sub(/.*: *"/, "", s); sub(/"$/, "", s)
        if (s !~ /^127\./) a = a (a == "" ? "" : ",") s
      }
    }
    print $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, a
  }'
REMOTE
}

[ "${PVE_ON:-}" != list ] || return 0

VMID=${H9G_TARGET:-}
[ -n "$VMID" ] || h9g_refuse "which guest? run it on a row (a VMID)"
case "$VMID" in *[!0-9]*) h9g_refuse "not a Proxmox VMID: $VMID" ;; esac

# The guest's kind, from the host: a container has a pct config, a VM a qm one.
found=$(ssh_run "if pct config $VMID >/dev/null 2>&1; then echo ct; elif qm config $VMID >/dev/null 2>&1; then echo vm; fi" 2>/dev/null) \
  || die "can't reach ${SSH_DEST}, or it isn't a Proxmox host (no qm/pct)"
[ -n "$found" ] || h9g_refuse "no guest $VMID on ${SSH_DEST}"
KIND=$found
if [ -n "${H9G_ROW_KIND:-}" ] && [ "$H9G_ROW_KIND" != "$KIND" ]; then
  h9g_refuse "$VMID is a $([ "$KIND" = ct ] && echo container || echo VM), not a $([ "$H9G_ROW_KIND" = ct ] && echo container || echo VM): $KIND/$VMID"
fi
if [ "$KIND" = vm ]; then TOOL=qm; else TOOL=pct; fi
NAME=$(ssh_run "$TOOL config $VMID" | awk -F': ' '($1 == "name" || $1 == "hostname") && !found++ { print $2 }')
if [ "$KIND" = vm ]; then WHAT="VM $VMID${NAME:+ ($NAME)}"; else WHAT="container $VMID${NAME:+ ($NAME)}"; fi

# state -> running, stopped, paused... (pct/qm status).
state() { ssh_run "$TOOL status $VMID" | awk '{ print $2 }'; }
STATUS=$(state)

# shutdown_cmd SECONDS FORCE -> a clean shutdown (FORCE=1: then a hard stop if it times out).
shutdown_cmd() {
  if [ "$2" = 1 ]; then
    printf '%s shutdown %s --timeout %s || %s stop %s' "$TOOL" "$VMID" "$1" "$TOOL" "$VMID"
  else
    printf '%s shutdown %s --timeout %s' "$TOOL" "$VMID" "$1"
  fi
}

PVE_ARGS=()
# pve_fetch -> PVE_ARGS: pveedit.py's arguments for the guest (its config).
pve_fetch() {
  edit_dir
  ssh_run "$TOOL config $VMID" >"$EDIT_DIR/config" || die "can't read $WHAT's config"
  PVE_ARGS=(--config "$EDIT_DIR/config" --vmid "$VMID")
}

# conf_ok FILE -> 0 when every line is a comment, `key: value`, a [section] or empty.
conf_ok() {
  awk '!/^(#.*|\[[^]]+\]|[a-z][a-z0-9_-]*: .*|)$/ { printf "    line %d: %s\n", NR, $0; bad = 1 } END { exit bad }' "$1"
}

# config_shown < a pct/qm config -> the same with its description written out:
# Proxmox keeps it URL-encoded on one line (Web server%0Aowner%3A ops); each of
# its lines here is indented under `description:`. Only for reading (describe).
config_shown() {
  python3 -c 'import sys, urllib.parse
for line in sys.stdin:
    if line.startswith("description: "):
        text = urllib.parse.unquote(line[len("description: "):].rstrip("\n")).splitlines() or [""]
        sys.stdout.write("description: " + text[0] + "".join("\n  " + t for t in text[1:]) + "\n")
    else:
        sys.stdout.write(line)'
}
