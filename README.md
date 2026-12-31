# server-cfg
The NixOS flake for all my servers, both at home and in the cloud.

```
        .-------.
       /  .-----+--.
      |  (          )
    .-|   '-----+--'
    | |         |
    | |         |
    '-|   .-.   |
      |   | |   |
      '---' '---'
```

## How it works
Almost everything that's open to the internet runs on `external0`, a VM on my Proxmox cluster at home (email is still on `amogus6` for now). No ports are forwarded at home. Instead, `external0` connects out to a VPS over WireGuard, and the VPS sends traffic back through the tunnel.

```
                       the internet
                             |
              +--------------+--------------+
              | websites, git               | email aliases
              v                             v
     +-----------------+           +-----------------+
     |     relay0      |           |     amogus6     |
     |  RackNerd VPS   |           |  Hetzner Cloud  |
     |     haproxy     |           |   SimpleLogin   |
     +-----------------+           +-----------------+
              ^
              |  WireGuard
              |  (external0 dials out, no ports forwarded)
              |
- - - - - - - | - - - - - - - - - - - - - - - - - - - - - - -
   home       |
              |
     +-----------------+   SFTP    +-----------------+
     |    external0    |---------->|     sftpgo      |
     |  Caddy and all  |           |  files, stored  |
     |  the services   |           |     on ZFS      |
     +-----------------+           +-----------------+
              ^
              |  pushes metrics
     +-----------------+           +-----------------+
     |     metrics     |           |    internal0    |
     |   Prometheus    |           |     Frigate     |
     |   (collector)   |           |    (cameras)    |
     +-----------------+           +-----------------+
```

`relay0` can't read any of the traffic, because TLS is only decrypted once it gets to `external0`. If `external0` gets hacked, Proxmox's firewall blocks it from the rest of my home network. The one exception is SFTP to `sftpgo`, since that's where Nextcloud keeps its files.

### Getting in from outside
The things that aren't on the internet (`sftpgo`, `internal0`, `games`, Proxmox, the switch) are only reachable at home or over Tailscale. There are two subnet routers, so if one goes down Tailscale switches to the other.

```
                             +---------------+
                        +--->|  ts-router-1  |---+     +-----------+
  +----------------+    |    +---------------+   |     |   MGMT    |
  |  my laptop on  |----+                        +---->|  SERVERS  |
  |   Tailscale    |    |    +---------------+   |     |   HOME    |
  +----------------+    +--->|  ts-router-2  |---+     |    IOT    |
                             +---------------+         +-----------+
```

They also run DNS, so `git.parkalex.dev` goes straight to `external0` instead of through the VPS.

## Servers

| Host | Where | What it does |
|---|---|---|
| `external0` | Home VM | Everything on the internet, except for email |
| `internal0` | Home VM | Frigate |
| `games` | Home VM | Minecraft modpacks |
| `sftpgo` | Home VM | File storage |
| `metrics` | Home VM | Collects metrics from Proxmox, the switch, the iDRAC, the UPS, and the other servers |
| `ts-router-1`, `ts-router-2` | Home VMs | Tailscale subnet routers and DNS |
| `relay0` | RackNerd | Sits in front of `external0` |
| `amogus6` | Hetzner | SimpleLogin |
| `crewmate5` | Physical server | Prints my daily briefing on a receipt printer |
| `imposter4` | VPS | Just a Tailscale exit node until its contract runs out |

## Services

| Service | Where | What it's for |
|---|---|---|
| Authentik | auth.parkalex.dev | One login (called SussyNet) for most of these |
| Nextcloud | fs.parkalex.dev | Files and share links |
| Forgejo | git.parkalex.dev | Git, also mirrors some of my GitHub repos |
| BookStack | wiki.parkalex.dev | Wiki |
| SearXNG | search.sus.cx | Search engine |
| Sussy Map | map.sus.cx | Map of Yale with shared nicknames and notes |
| SimpleLogin | m.sus.cx | Email aliases |
| Homepage | dash.parkalex.dev | Links to all of this |
| [parkalex.dev](https://parkalex.dev) onion | Tor only | A copy of my website; the main one is on Vercel |
| Grafana | grafana.parkalex.dev | Graphs |
| SFTPGo | bighdd.sus.cx | Files over SFTP and the web (home/Tailscale only) |
| Frigate | frigate.sus.cx | Cameras (home/Tailscale only) |
| Minecraft | 10.67.20.103 | Modpack servers (home/Tailscale only) |

## Every night
The servers back up and update themselves. Times are Eastern.

```
 01:00       01:30        03:00                 04:30         06:00
   |           |            |                     |             |
   +-----------+------------+---------------------+-------------+
   |           |            |                     |             |
 sftpgo     external0    everyone else         ts-router-2    no more
 backs up   backs up     updates, and          goes last, so  reboots
                         reboots if needed     DNS stays up
```

Before the updates, a GitHub Action bumps `flake.lock` and test builds every server. If the build fails, nothing gets pushed and the servers stay on what they have. My own repos (`sussy-map` and `receipt-printer`) are left out, because their code runs on the servers. Those get updated by hand. My website (`parkalex.dev-ng`) is only static files, so it's included, and if it doesn't build it stays at the old version while everything else still updates.

Backups are encrypted with restic and go to a Hetzner Storage Box. Slack hears about every update, every reboot, and anything that breaks.

## How to use
```
flake.nix     every server is listed here
hosts/        one folder per server: disks, network, which services it runs
modules/      shared config: SSH, updates, Tailscale, the relay, metrics
services/     one folder per service
```

**Install a new server:** (this wipes the disk)
```sh
nix run github:nix-community/nixos-anywhere -- --flake .#<host> --target-host root@<ip>
```

**Update a server right now:** push to `main`, then run this on the server
```sh
rebuild
```

**Add a service:** make a folder in `services/`, then import it in the `default.nix` of the host that should run it.

**Update one of my own repos:**
```sh
nix flake update sussy-map
```

### Secrets
This repo is public, so secrets stay on the servers in `/var/lib/secrets`. Passwords that only the server needs get generated the first time it boots. The rest (Slack webhook, API tokens, etc) have to be added by hand, and the comments at the top of each file say how.

## Security
- SSH only takes keys, no passwords. The YubiKey ones only work from inside Tailscale.
- Services run as their own users, and most of them are sandboxed with systemd or in containers.
- Old NixOS generations get deleted after 7 days.
