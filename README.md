# proxmox

An h9g playbook pack: Proxmox VE: debug, guests (the guest verbs and the live view's guest keys), create a container, Docker in a container.

Its playbooks are on the `proxmox` page, so they are commands on Proxmox hosts
(`h9g <host> <command>`) and rows in the live view's action menu (`a`).

- `create`
- `ct-docker`
- `debug`
- `guests`

## Installing

```bash
git submodule add -- <this repository's URL> packs/proxmox
git -C packs/proxmox log -p                    # review what you are about to trust
python3 -m homelab_cli.lint --pack proxmox     # static checks; never runs it
git -C packs/proxmox rev-parse HEAD            # the commit to trust
```

Then add that commit to `config/trusted-packs.json` (see h9g's docs/PACKS.md).

## What it can reach

Pack playbooks run in h9g's container with this checkout and h9g's `lib/`
read-only. They get only the settings listed in `homelab-pack.json` (`env`).
To reach your hosts over ssh they need your keys: set `"packs": true` on the
`~/.ssh` mount in h9g's `config/runtime.local.json`.

Settings a host has under its own name (`NAS_STACKS_DIR` for a host named
`nas`) can't be listed in advance, so they don't reach the pack: name hosts
after their platform (`unraid`, `pve`) or pass the matching flag.
