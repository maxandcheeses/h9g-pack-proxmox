#!/usr/bin/env python3
"""The proxmox pack's edit plans (h9g docs/STANDARD.md §7.8): a container's
or VM's settings (pct/qm set, disk resizes, list fields as N:SPEC), from its
config file:

  pveedit.py values|plan ct|vm --config FILE --vmid ID [--want F --script S]

The shared part (Spec, Plan, sizes, quoting, the command line) is h9g's
lib/edit.py; lib/edit.sh runs this module ($EDIT_PY, set by this pack's
lib/). Python 3.9+, standard library only.
"""

import os
import re
import sys
from typing import Dict, List, Tuple
from urllib.parse import unquote

sys.path.insert(0, os.environ.get("HOMELAB_LIB") or os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                                                 "..", "..", "..", "lib"))
import edit as E  # noqa: E402
from edit import (  # noqa: E402  (h9g's lib/edit.py)
    NOTHING, Plan, Refused, Spec, parse_yesno, q, read, yesno)


# ------------------------------------------------------------------ Proxmox

PVE_CT = [("hostname", "one"), ("cores", "one"), ("cpulimit", "one"), ("memory", "one"), ("swap", "one"),
          ("onboot", "one"), ("startup", "one"), ("notes", "one"), ("protection", "one"),
          ("features", "one"), ("tag", "list"), ("net", "list"), ("mp", "list"), ("resize", "list")]
PVE_VM = [("name", "one"), ("sockets", "one"), ("cores", "one"), ("cpu", "one"), ("memory", "one"),
          ("balloon", "one"), ("onboot", "one"), ("startup", "one"), ("notes", "one"),
          ("protection", "one"), ("boot", "one"), ("agent", "one"), ("ciuser", "one"), ("tag", "list"),
          ("net", "list"), ("ipconfig", "list"), ("resize", "list")]
PVE_BOOL = {"onboot", "protection"}
PVE_STR = re.compile(r"^[A-Za-z0-9=,._:/@+;%-]*$")
DISK_RE = re.compile(r"^(rootfs|mp\d+|(?:ide|sata|scsi|virtio|efidisk|tpmstate)\d+)$")
TAG_RE = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_+.-]*$")          # Proxmox's pve-tag
NOTES_MAX = 8192                                                # Proxmox's limit on a description


def notes_out(text: str) -> str:
    """Notes (Proxmox's description) as one line: a line break is \\n, a backslash \\\\."""
    return text.replace("\\", "\\\\").replace("\n", "\\n")


def notes_in(text: str) -> str:
    """notes_out backwards; any other backslash stays as typed."""
    return re.sub(r"\\([n\\])", lambda m: "\n" if m.group(1) == "n" else "\\", text)


class Shell(str):
    """An argument that is already sh code: not quoted again."""


def sh_text(text: str) -> str:
    """text as one sh word on one line: line breaks through printf %b, which
    only reads backslashes (every one doubled here, so no \\c or \\0)."""
    if "\n" not in text:
        return q(text)
    return Shell('"$(printf %b ' + q(text.replace("\\", "\\\\").replace("\n", "\\n")) + ')"')


def pve_parse(text: str) -> Dict[str, str]:
    conf: Dict[str, str] = {}
    desc: List[str] = []
    for line in text.splitlines():
        if line.startswith("["):
            break                                      # snapshots follow
        if line.startswith("#"):                       # the config file: one line each, encoded
            desc.append(unquote(line[1:]))
            continue
        k, sep, v = line.partition(":")
        if sep:
            conf[k.strip()] = v.strip()
    if "description" in conf:                          # pct/qm config encode it (%0A, %3A, UTF-8)
        conf["description"] = unquote(conf["description"])
    elif desc:
        conf["description"] = "\n".join(desc)
    return conf


def _size_of(spec: str) -> str:
    m = re.search(r"(?:^|,)size=([0-9.]+[KMGT]?)", spec)
    return m.group(1) if m else ""


def pve_now(kind: str, conf: Dict[str, str]) -> Tuple[Dict[str, object], List[str]]:
    fields = PVE_CT if kind == "ct" else PVE_VM
    now: Dict[str, object] = {}
    notes = []
    for f, k in fields:
        if k == "one":
            v = conf.get("description" if f == "notes" else f, "")
            if f in PVE_BOOL:
                v = yesno(v == "1")
            if f == "notes":
                v = notes_out(v.rstrip("\n"))
            now[f] = v
    now["tag"] = [t for t in re.split(r"[;, ]+", conf.get("tags", "")) if t]
    idx = lambda p: sorted((int(k[len(p):]), v) for k, v in conf.items() if re.fullmatch(rf"{p}\d+", k))
    now["net"] = [f"{i}:{v}" for i, v in idx("net")]
    if kind == "ct":
        now["mp"] = [f"{i}:{re.sub(r',?size=[0-9.]+[KMGT]?', '', v)}" for i, v in idx("mp")]
    else:
        now["ipconfig"] = [f"{i}:{v}" for i, v in idx("ipconfig")]
    disks = []
    for k, v in sorted(conf.items()):
        if DISK_RE.match(k) and "media=cdrom" not in v and _size_of(v):
            disks.append(f"{k}={_size_of(v)}")
    now["resize"] = disks
    return now, notes


def _bytes(s: str) -> int:
    m = re.fullmatch(r"([0-9.]+)([KMGT]?)", s.upper())
    if not m:
        return -1
    return int(float(m.group(1)) * {"": 1, "K": 1024, "M": 1024 ** 2, "G": 1024 ** 3, "T": 1024 ** 4}[m.group(2)])


def plan_pve(args, want) -> int:
    kind, vmid = args.kind, args.vmid
    conf = pve_parse(read(args.config))
    fields = PVE_CT if kind == "ct" else PVE_VM
    now, notes = pve_now(kind, conf)
    spec = Spec(fields, now, notes, ["then-restart"] + (["drop"] if kind == "ct" else []))
    if args.mode == "values":
        print(spec.values())
        return 0
    ch = spec.wanted(want, lambda f, a, b: f == "notes" and notes_in(a) == notes_in(b))
    if not ch:
        print(f"{'container' if kind == 'ct' else 'VM'} {vmid} already has these settings.")
        return NOTHING
    tool = "pct" if kind == "ct" else "qm"
    sets: List[str] = []
    dels: List[str] = []
    resizes: List[Tuple[str, str]] = []
    plan = Plan()
    for f, v in ch.items():
        plan.change(f, now.get(f), v)
        if f == "tag":
            for t in v:
                if not TAG_RE.match(t):
                    raise Refused(f"--tag must be letters, digits and _ + . - (one tag per --tag): {t}")
            if v:
                sets += ["--tags", ";".join(dict.fromkeys(v))]
            else:
                dels.append("tags")
        elif f in ("net", "mp", "ipconfig"):
            old = {i.split(":", 1)[0]: i.split(":", 1)[1] for i in now[f]}
            new: Dict[str, str] = {}
            free = 0
            for item in v:
                n, sep, spec_ = item.partition(":")
                if not (sep and n.isdigit()):
                    spec_, n = item, ""
                if not PVE_STR.match(spec_):
                    raise Refused(f"--{f}: only letters, digits and = , . _ : / @ + ; % - : {item}")
                if not n:
                    while str(free) in old or str(free) in new:
                        free += 1
                    n = str(free)
                new[n] = spec_
            for n, s in new.items():
                if old.get(n) != s:
                    if f == "mp" and n in old:
                        size = _size_of(conf.get(f"mp{n}", ""))
                        s = s + (f",size={size}" if size and "size=" not in s else "")
                    sets += [f"--{f}{n}", s]
            for n in old:
                if n not in new:
                    if f == "mp" and not args.drop:
                        raise Refused(f"--mp: removing mp{n} detaches that volume from it: pass --drop if that is meant")
                    dels.append(f"{f}{n}")
        elif f == "resize":
            old = dict(i.split("=", 1) for i in now["resize"])
            for item in v:
                disk, sep, size = item.partition("=")
                if not sep or not DISK_RE.match(disk) or _bytes(size) < 0:
                    raise Refused(f"--resize must be DISK=SIZE like {'rootfs=20G' if kind == 'ct' else 'scsi0=40G'}: {item}")
                if disk not in old:
                    raise Refused(f"--resize: {disk} isn't one of its disks ({', '.join(old) or 'none'})")
                if _bytes(size) < _bytes(old[disk]):
                    raise Refused(f"--resize: {disk} is {old[disk]}; disks only grow, never shrink")
                if _bytes(size) > _bytes(old[disk]):
                    resizes.append((disk, size))
        else:
            if f in PVE_BOOL:
                v = "1" if parse_yesno(v, f) else "0"
            elif f in ("cores", "sockets", "memory", "swap", "balloon") and v and not v.isdigit():
                raise Refused(f"--{f} must be a whole number{' (MiB)' if f in ('memory', 'swap', 'balloon') else ''}: {v}")
            elif f == "cpulimit" and v and not re.fullmatch(r"\d+(\.\d+)?", v):
                raise Refused(f"--cpulimit must be a number like 1.5: {v}")
            elif f in ("hostname", "name") and v and not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]*", v):
                raise Refused(f"--{f} must be a host name: {v}")
            elif f == "notes":
                v = notes_in(v)
                if len(v.encode("utf-8")) > NOTES_MAX:
                    raise Refused(f"--notes is longer than Proxmox keeps ({NOTES_MAX} bytes)")
            elif v and not PVE_STR.match(v):
                raise Refused(f"--{f}: only letters, digits and = , . _ : / @ + ; % - : {v}")
            opt = "description" if f == "notes" else f
            if v == "":
                dels.append(opt)
            else:
                sets += [f"--{opt}", sh_text(v) if f == "notes" else v]
    if not (sets or dels or resizes):
        print(f"{'container' if kind == 'ct' else 'VM'} {vmid} already has these settings.")
        return NOTHING
    if sets or dels:
        plan.run(f"{tool} set {vmid} " + " ".join(x if isinstance(x, Shell) else q(x) for x in sets) + (f" --delete {q(','.join(dels))}" if dels else ""))
    for disk, size in resizes:
        plan.run(f"{tool} resize {vmid} {q(disk)} {q(size)}")
    plan.raw(f"if {tool} pending {vmid} 2>/dev/null | grep -qE '^(new|del)'; then say 'some changes wait for a restart:'; "
             f"{tool} pending {vmid} | grep -E '^(new|del)' | sed 's/^/      /'; echo PENDING; fi")
    plan.emit(args.script, f"Edit {'container' if kind == 'ct' else 'VM'} {vmid}:")
    return 0


# ------------------------------------------------------------------ main

def main(argv: List[str]) -> int:
    return E.run(argv, {"ct": plan_pve, "vm": plan_pve},
                 {"--config": {}, "--vmid": {"default": ""}, "--drop": {"action": "store_true"}}, prog="pveedit.py")


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
