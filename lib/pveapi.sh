# shellcheck shell=bash
# The Proxmox VE API for actions running over a host's API connection
# (docs/STANDARD.md §16, H9G_VIA=api): h9g's lib/api.sh with Proxmox's
# token header, and what the guests and debug actions read from it. Answers
# are parsed with python3 (standard library). A token with PVEAuditor lists
# and checks; the power verbs need VM.PowerMgmt (Proxmox refuses them
# otherwise, and the refusal is shown).
# shellcheck source=/dev/null
source "$LIB/api.sh"
api_header 'Authorization: PVEAPIToken=%s'
PVE_API=/api2/json

# pve_py CODE -> python3 reading the JSON answer on stdin as `d` (its "data").
pve_py() {
  python3 -c 'import json, sys
d = json.load(sys.stdin).get("data")
'"$1"
}

# pve_node -> the name of the node that answers at this address (cluster/status: local).
pve_node() {
  api_get "$PVE_API/cluster/status" | pve_py '
nodes = [n for n in d or [] if n.get("type") == "node"]
mine = [n for n in nodes if n.get("local")] or nodes[:1]
print(mine[0]["name"] if mine else "")'
}

# pve_api_rows -> guest rows (tab-separated, as pve_list_script's):
# KIND ID STATUS NAME HOST CPU MEM MAXMEM UPTIME INFO ADDRESSES, the cluster's
# (templates left out). ADDRESSES: a running VM's IPv4 addresses from its guest
# agent (3 seconds at most each; none without the agent or the privilege).
pve_api_rows() {
  local rows line kind id status rest node a
  rows=$(api_get "$PVE_API/cluster/resources?type=vm" | pve_py '
for r in sorted(d or [], key=lambda r: r.get("vmid", 0)):
    if r.get("template"):
        continue
    f = ["ct" if r.get("type") == "lxc" else "vm", r.get("vmid", ""), r.get("status", ""), r.get("name", ""),
         r.get("node", ""), "%.1f" % ((r.get("cpu") or 0) * 100), r.get("mem") or 0, r.get("maxmem") or 0,
         r.get("uptime") or 0, r.get("tags", "")]
    print("\t".join(str(x).replace("\t", " ").replace("\n", " ") for x in f))') || return 1
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    IFS=$'\t' read -r kind id status _ node rest <<<"$line"
    a=''
    if [ "$kind" = vm ] && [ "$status" = running ] && [[ "$id" =~ ^[0-9]+$ ]] && [[ "$node" =~ ^[A-Za-z0-9.-]+$ ]]; then
      a=$(API_TIMEOUT=3 api_get "$PVE_API/nodes/$node/qemu/$id/agent/network-get-interfaces" 2>/dev/null | pve_py '
out = []
for i in (d or {}).get("result", []):
    for ip in i.get("ip-addresses") or []:
        v = ip.get("ip-address", "")
        if ip.get("ip-address-type") == "ipv4" and v and not v.startswith("127."):
            out.append(v)
print(",".join(out))' 2>/dev/null) || a=''
    fi
    printf '%s\t%s\n' "$line" "$a"
  done <<<"$rows"
}

# pve_api_guest VMID -> "NODE KIND STATUS NAME" (KIND ct or vm), nothing when there is no such guest.
pve_api_guest() {
  api_get "$PVE_API/cluster/resources?type=vm" | pve_py "
for r in d or []:
    if str(r.get('vmid')) == '$1':
        print(r.get('node', ''), 'ct' if r.get('type') == 'lxc' else 'vm', r.get('status', ''),
              (r.get('name') or '').replace(' ', '_'))
        break"
}

# pve_api_do 'METHOD PATH [JSON]' -> one call that starts a Proxmox task, and
# waits for the task (up to its timeout plus a minute): 0 when it ended OK.
pve_api_do() {
  local method=${1%% *} rest=${1#* } path body upid node st i
  path=${rest%% *}; body=''; [ "$path" = "$rest" ] || body=${rest#* }
  upid=$(api_call "$method" "$path" "$body" | pve_py 'print(d or "")') || return 1
  [ -n "$upid" ] || return 0                       # nothing to wait for
  node=$(printf '%s' "$upid" | cut -d: -f2)
  upid=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$upid")
  for ((i = 0; i < ${PVE_TASK_WAIT:-300}; i++)); do
    st=$(api_get "$PVE_API/nodes/$node/tasks/$upid/status" | pve_py '
print(d.get("status", ""), d.get("exitstatus", "") or "-")') || return 1
    case "$st" in
      "stopped OK") return 0 ;;
      stopped*) echo "the task ended: ${st#stopped }" >&2; return 1 ;;
    esac
    sleep 1
  done
  echo "the task is still running after ${PVE_TASK_WAIT:-300}s" >&2
  return 1
}
