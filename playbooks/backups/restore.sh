#!/usr/bin/env bash
# backups restore: the archive as a guest: a new one (--vmid, or the next
# free id), or over the one with that id with --replace (it must be stopped).
set -euo pipefail
# shellcheck source=_lib.sh
source "$(dirname "$0")/_lib.sh"
the_backup
case "$B_KIND" in ct|vm) ;; *) h9g_refuse "can't tell whether $VOLID is a container's or a VM's" ;; esac
id=${H9G_IN_VMID:-}
if [ -z "$id" ]; then
  id=$(ssh_run "pvesh get /cluster/nextid" | tr -dc 0-9) || die "can't ask ${SSH_DEST} for the next free id"
  [ -n "$id" ] || die "${SSH_DEST} gave no free id"
fi
there=$(ssh_run "if pct config $id >/dev/null 2>&1; then echo ct; elif qm config $id >/dev/null 2>&1; then echo vm; fi")
storage=${H9G_IN_STORAGE:-}
force=""
if [ -n "$there" ]; then
  [ "${H9G_IN_REPLACE:-0}" = 1 ] || h9g_refuse "--vmid: $there/$id is a guest on ${SSH_DEST}: leave --vmid out for a new one, or give --replace to overwrite it"
  [ "$there" = "$B_KIND" ] || h9g_refuse "--vmid: $id is a $there there, and this backup is a $B_KIND's"
  st=$(ssh_run "$([ "$there" = vm ] && echo qm || echo pct) status $id" | awk '{ print $2 }')
  [ "$st" = stopped ] || h9g_refuse "$there/$id is $st: stop it first (it would be overwritten)"
  force=" --force 1"
fi
if [ "$B_KIND" = ct ]; then
  cmd="pct restore $id $VOLID${storage:+ --storage $storage}$force"; start="pct start $id"
else
  cmd="qmrestore $VOLID $id${storage:+ --storage $storage}$force"; start="qm start $id"
fi
if h9g_planning; then
  if [ -n "$there" ]; then
    echo "Restore $VOLID ($(human "${B_SIZE:-0}")) over $there/$id on ${SSH_DEST}: everything in $there/$id now is lost"
  else
    echo "Restore $VOLID ($(human "${B_SIZE:-0}")) as a new $B_KIND/$id on ${SSH_DEST}"
  fi
  h9g_plan "$cmd"
  [ "${H9G_IN_START:-0}" != 1 ] || h9g_plan "$start"
  exit 0
fi
step "Restoring $VOLID as $B_KIND/$id"
ssh_run "$cmd"
[ "${H9G_IN_START:-0}" != 1 ] || ssh_run "$start"
h9g_result guest "$B_KIND/$id"
ok "restored as $B_KIND/$id"
