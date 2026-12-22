#!/usr/bin/env bash
# debug api-check (docs/STANDARD.md §16 rule 5): the host's API answers (its
# TLS pin or CA held: a mismatch fails here, before anything is sent), the
# token is accepted, and what it may do: VM.Audit lists guests, VM.PowerMgmt
# runs the power verbs. Read-only.
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
if ! v=$(api_get "$PVE_API/version" 2>&1); then
  h9g_check fail "the API at ${TARGET_API_URL} didn't answer: ${v##*api: }" "api"
  exit 0
fi
printf '%s' "$v" | pve_py 'print("::h9g check\tok\tProxmox VE %s answers (the token is accepted)\tapi" % (d or {}).get("version", "?"))'
if ! p=$(api_get "$PVE_API/access/permissions" 2>&1); then
  h9g_check warn "can't read what the token may do: ${p##*api: }" "token"
  exit 0
fi
printf '%s' "$p" | pve_py '
def has(priv):
    return any((d or {}).get(path, {}).get(priv) for path in ("/", "/vms"))
for priv, does in (("VM.Audit", "lists guests"), ("VM.PowerMgmt", "the power verbs")):
    if has(priv):
        print("::h9g check\tok\tthe token has %s: %s\t%s" % (priv, does, priv))
    else:
        print("::h9g check\twarn\tthe token lacks %s on /vms: %s over the API are refused (ssh still works)\t%s"
              % (priv, does, priv))'
