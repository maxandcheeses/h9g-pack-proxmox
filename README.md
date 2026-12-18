# proxmox

An h9g playbook pack: Proxmox VE: debug, guests (the guest verbs and the live view's guest keys), create a container, Docker in a container.

Its playbooks are on the `proxmox` page, so they are commands on Proxmox hosts
(`h9g <host> <command>`) and rows in the live view's action menu (`a`).

- `create` (v3): `templates` (what a new container can use; the default),
  `ct` (a new container, the newest Alpine by default; every field an
  input, defaults from `PVE_CT_*`), and `docker`: a recipe that creates a
  container, installs Docker, sets up ssh for your key and shows its status.
- `ct-docker` (v3, for containers: `h9g <host> ct/ID ct-docker ...` and a
  container's action menu): `status`, `install` (Docker and Compose; sets
  nesting/keyctl), `ssh` (sshd and your public key for root).
- `debug` (v3): read-only checks: overview, dmesg, logs, failed, top, network, versions, cluster, guests, storage, services, tasks
- `guests` (v3, hidden): its containers and VMs are its guests (`ct/ID`,
  `vm/ID`, or a bare VMID): start, shut down, stop, restart, reset, describe,
  logs, shell, edit (pct/qm set and resize) and edit the config file (raw),
  each with a plan first. A running container is a context (`enter`: `pct
  exec`; a `docker` probe), so the docker pack's playbooks run inside one with
  Docker (`h9g <host> ct/ID compose list`); a running VM is entered over ssh
  (its addresses from the guest agent, or a linked ssh config entry or an h9g
  host). Its code is in `lib/pve.sh`, and edit plans in
  `lib/pveedit.py` (built on h9g's `lib/edit.py`).

## Installing

h9g's live view offers it: `:packs` lists `proxmox` as available, and `n` on
that row shows its review at the commit h9g was tested with and trusts it
once you confirm. Any other commit: `n` on the packs table with this
repository's URL and a tag, branch or commit. To check it yourself first:

```bash
git clone <this repository's URL> && cd h9g-pack-proxmox
git log -p                                            # what you are about to trust
python3 -m homelab_cli.lint --pack proxmox   # in h9g's checkout: static checks; never runs it
```

## What it can reach

Pack playbooks run in h9g's container with this checkout and h9g's `lib/`
read-only. They get only the settings listed in `homelab-pack.json` (`env`).
To reach your hosts over ssh they need your keys: set `"packs": true` on the
`~/.ssh` mount in your h9g `runtime.json` (`h9g info` shows where).

Settings a host has under its own name (`NAS_STACKS_DIR` for a host named
`nas`) can't be listed in advance, so they don't reach the pack: name hosts
after their platform (`unraid`, `pve`) or pass the matching flag.
