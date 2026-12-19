# h9g-pack-proxmox

A pack for [h9g](https://github.com/maxandcheeses/h9g), the k9s-style live view for your homelab: **Proxmox
VE**. Your containers and VMs as guests you can start, stop, edit and get
into. New containers from a form, Docker in a container, and read-only
checks for the host.

## What you get

| Playbook | In the live view | Actions (keys) |
| --- | --- | --- |
| `guests` | a host's guests (`ct/ID`, `vm/ID`) | `u` start, `x` shut down, `^K` stop, `r` reboot, `e` edit (`pct`/`qm set`, resize), `l` logs, `s` shell (`pct enter`, or a VM's serial console), `d` describe; in `a`: reset, raw (the config file in your editor) |
| `create` | `a` on the host | `templates` (what a new container can use), `ct` (a new container: the newest Alpine by default, every field a form input), `docker` (a recipe: a container, Docker in it, ssh with your key, its status) |
| `ct-docker` | `a` on a container | `status`, `install` (Docker and Compose; turns on nesting and keyctl), `ssh` (sshd and your public key for root) |
| `debug` | `a` on the host | read-only: overview, versions, cluster, guests, storage, services, tasks, failed units, logs, dmesg, top, network |

A running container is a *context* in h9g: Enter (or `o`) goes inside it.
If it runs Docker, the [docker pack](https://github.com/maxandcheeses/h9g-pack-docker)'s
tables work there (`:compose`, `:networks`...), through `pct exec`. A running
VM is entered over ssh: its address from the guest agent, or an ssh config
entry you link to it.

A container's logs take a time range, timestamps and its previous boot in h9g's
logs pane (`0`-`9`, `t`, `p`). VMs have no log over ssh: use their shell.

## Settings

Set these in h9g's `local.env` (`h9g info` shows where; its `local.env.example` lists them). Every action also gets the host it runs on (`TARGET_HOST`, `TARGET_PORT`, `TARGET_USER`, `TARGET_ALIAS`, `TARGET_KEY`, `TARGET_PLATFORM`) from h9g: the host you added with `n`, or picked from `~/.ssh/config`.

| Setting | What it is | Default |
| --- | --- | --- |
| `PVE_HOST` | the Proxmox host (an address or an ssh config alias) | — |
| `PVE_SSH_PORT / PVE_SSH_USER` | ssh to it | 22 / root |
| `PVE_SHUTDOWN_TIMEOUT` | seconds a clean shutdown waits | 180 |
| `PVE_CT_TEMPLATE, PVE_CT_TEMPLATE_STORAGE` | a new container's template, and where templates are | `alpine`, — |
| `PVE_CT_STORAGE` | where a new container's disk goes | — |
| `PVE_CT_CORES, PVE_CT_MEMORY, PVE_CT_SWAP, PVE_CT_DISK` | a new container's size (MiB, GiB) | 1, 512, 512, 4 |
| `PVE_CT_BRIDGE, PVE_CT_VLAN` | a new container's network | `vmbr0`, — |

These are the form's defaults. `create ct` still shows every field before
anything is made.

## Layout

`playbooks/<name>/playbook.json` says what each action takes and whether it
changes anything; one script per action. Shared code is in `lib/`: `pve.sh`
(the connection and guest lookups) and `pveedit.py` (edit plans; built on
h9g's `lib/edit.py`).

## Install

You need [h9g](https://github.com/maxandcheeses/h9g) (macOS, Debian, Alpine or Fedora; Python 3.9+, and
Docker or Podman for container mode). In its live view:

1. `:packs` lists `proxmox` among the packs h9g offers.
2. `n` on that row fetches it and shows the review: the commit h9g was
   tested with, what each playbook may read and reach.
3. **Trust** pins that commit. Nothing runs before you confirm, and a later
   commit isn't trusted until you review it the same way (`e` on the row
   fetches the newest).

Any other commit, tag or branch: `n` on the packs table with this
repository's URL. To read it yourself first:

```bash
git clone https://github.com/maxandcheeses/h9g-pack-proxmox.git && cd h9g-pack-proxmox
git log -p                                        # what you are about to trust
python3 -m homelab_cli.lint --pack proxmox         # in h9g's checkout: static checks; never runs it
```

Pack playbooks reach your hosts over ssh only once you allow it: in h9g's
`config/runtime.local.json`, set `"packs": true` on the `~/.ssh` mount (h9g's
README, Setup). Even then only the actions that name `ssh` in their `mounts`
get your keys.

## Safety

- **Every change shows its plan first**: the exact commands, in a confirm.
  Nothing changes until you pick Run (or Apply).
- **`debug` is read-only**: no restarts, writes or free-form commands, and
  nothing that wakes sleeping disks.
- **Sandboxed**: pack playbooks run in h9g's container, with this checkout and
  h9g's `lib/` read-only. Each action gets only the settings it names (from
  the list in `homelab-pack.json`), never your whole config.
- **Your access rules apply**: h9g's `config/access.local.json` can allow
  these playbooks `all`, `read-only` or `none`, per playbook or action.
- **No secrets in the repository**: hosts, addresses and credentials stay in
  your gitignored h9g config.

## Testing

`tests/fixtures/*.json` (5 fixtures) run this pack's playbooks
through h9g's engine against stand-in tools (`qm`, `docker`, `journalctl`...),
so nothing touches a real host:

```bash
python3 -m homelab_cli.testkit /path/to/h9g-pack-proxmox     # in h9g's checkout
```

Changes follow h9g's [docs/STANDARD.md](https://github.com/maxandcheeses/h9g/blob/main/docs/STANDARD.md)
(playbook.json, the keys, the guest verbs) and
[docs/PACKS.md](https://github.com/maxandcheeses/h9g/blob/main/docs/PACKS.md) (packs and their security
model). Every playbook change comes with a fixture where a stand-in host can
show it.

## License

Copyright (C) 2026 Maxwell Luong

This pack is free software: you can redistribute it and/or modify it under the
terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version. It is distributed in the hope that it will be useful, but WITHOUT
ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS
FOR A PARTICULAR PURPOSE. See [LICENSE](LICENSE) for the full text
(GPL-3.0-or-later).
