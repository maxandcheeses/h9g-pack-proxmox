#!/usr/bin/env bash
# debug pulse: playbook.json says what it is and takes. Over the API: the
# node's /status (the same kv lines as dbg_pulse's, from Proxmox's numbers).
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
if [ "${H9G_VIA:-ssh}" = api ]; then
  node=$(pve_node) || die "can't ask the API which node it is"
  [[ "$node" =~ ^[A-Za-z0-9.-]+$ ]] || die "the API named no node"
  api_get "$PVE_API/nodes/$node/status" | pve_py '
def pct(part):
    part = part or {}
    t = part.get("total") or 0
    return str(int(part.get("used", 0) * 100 / t)) if t else "-"
cpus = (d.get("cpuinfo") or {}).get("cpus") or 1
load = (d.get("loadavg") or ["-"])[0]
try:
    cpu = str(int(float(load) * 100 / cpus))
except ValueError:
    cpu = "-"
for k, v in (("cpus", cpus), ("load", load), ("cpu", cpu), ("mem", pct(d.get("memory"))),
             ("disk", pct(d.get("rootfs"))), ("uptime", int(d.get("uptime") or 0))):
    print("::h9g kv\t%s\t%s" % (k, v))'
  exit 0
fi
dbg_pulse /
