#!/usr/bin/env bash
# @name: Edit
# @description: Change its settings, starting from what they are now
# @flags: [--kind ct|vm] [--vmid ID] [--hostname NAME] [--name NAME] [--sockets N] [--cores N] [--cpu TYPE] [--cpulimit N] [--memory MIB] [--swap MIB] [--balloon MIB] [--onboot yes|no] [--startup SPEC] [--notes TEXT] [--protection yes|no] [--features SPEC] [--boot SPEC] [--agent SPEC] [--ciuser USER] [--tag NAME]... [--net N:SPEC]... [--mp N:SPEC]... [--ipconfig N:SPEC]... [--resize DISK=SIZE]... [--then-restart] [--drop] [--timeout S] [--force] [--values] [--host HOST [--port N] [--user U] | --ssh-alias NAME] [--yes]
# @asks: hostname:new name:new sockets cores cpu cpulimit memory swap balloon onboot startup notes protection features boot agent ciuser tag net mp ipconfig resize then-restart drop
# @values: true
# @settings: PVE_HOST PVE_SHUTDOWN_TIMEOUT PVE_SSH_PORT PVE_SSH_USER
# @mounts: ssh
# @order: 110
#
# Change its settings, starting from what they are now
# (pct/qm set and resize; STANDARD.md §7.8). Containers:
# --hostname --cores --cpulimit --memory --swap (MiB) --onboot
# --startup --notes --protection --features, and lists
# --tag NAME, --net N:SPEC, --mp N:SPEC (removing one needs --drop),
# --resize DISK=SIZE (rootfs=20G; disks only grow). VMs: --name
# --sockets --cores --cpu --memory --balloon --onboot --startup
# --notes --protection --boot --agent --ciuser, --tag NAME,
# --net N:SPEC, --ipconfig N:SPEC, --resize (scsi0=40G). An
# empty value removes a setting. --notes is the Notes panel
# (Proxmox's description): \n is a line break, \\ a backslash.
# --tag is given once per tag; the tags given replace them all
# (--tag '' removes every tag). Changes Proxmox keeps pending
# until a restart are listed; --then-restart shuts it down and
# starts it, otherwise it only asks (default no). --values
# prints what it has now

# shellcheck disable=SC2153  # _lib.sh sets the globals
set -euo pipefail
# shellcheck disable=SC2034  # read by _lib.sh
ACTION='edit'
# shellcheck source=/dev/null
source "$(dirname "$0")/_lib.sh"
guest
pve_edit
