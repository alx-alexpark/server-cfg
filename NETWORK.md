# Network

How my home network is laid out. The router's config isn't in this repo, so the router parts are a snapshot from 2026-12-24.

Everything at home is in `10.67.0.0/16`, except the old LAN. The VLAN ID is the third octet, so VLAN 20 is `10.67.20.0/24`. The router is `.1` on every VLAN.

## VLANs

| VLAN | Name | Subnet | Gateway | DHCP pool | What's on it |
|---|---|---|---|---|---|
| 10 | MGMT | `10.67.10.0/24` | `10.67.10.1` | `.200`–`.249` | Router, switches, access points, Proxmox, iDRAC, Tailscale routers, metrics |
| 20 | SERVERS | `10.67.20.0/24` | `10.67.20.1` | `.50`–`.99` | VMs that run services |
| 40 | HOME | `10.67.40.0/24` | `10.67.40.1` | `.20`–`.249` | Phones, laptops, TVs, consoles |
| 50 | IOT | `10.67.50.0/24` | `10.67.50.1` | `.20`–`.249` | Smart plugs, sensors, other smart devices |
| 60 | GUEST | `10.67.60.0/24` | `10.67.60.1` | `.20`–`.249` | Guests, internet only |
| 70 | CAMERAS | `10.67.70.0/24` | `10.67.70.1` | `.100`–`.249` | Cameras, no internet |
| 27 | Old LAN | `10.27.0.0/16` | `10.27.1.1` | `10.27.0.100`–`.249` | Legacy, don't put anything new here |

### Other networks

| Subnet | What it is |
|---|---|
| `100.64.0.0/10` | Tailscale |
| `10.100.0.0/24` | WireGuard between `relay0` (`.1`) and `external0` (`.2`) |
| `10.250.25.0/24` | SimpleLogin's containers, only inside its host |

## Physical layout

```
                     internet
                        |
                       eth0
              +-------------------+
              |      router       |
              |      OpenWrt      |
              +-------------------+
               eth1 eth2 eth3 eth4
                |    |    |    |
     old LAN ---+    |    |    +--- sw1 (OS6860-P48)
        MGMT --------+    +-------- Zyxel GS1200-8HPv3
```

| Router port | Goes to | Untagged | Tagged |
|---|---|---|---|
| `eth0` | Internet | - | - |
| `eth1` | Backup port | 27 | - |
| `eth2` | Management port | 10 | - |
| `eth3` | Zyxel, port 8 | - | 10, 20, 27, 40, 50, 60, 70 |
| `eth4` | `sw1` | - | 10, 20, 27, 40, 50, 60, 70 |

The router has one bridge per VLAN, so traffic between the two switches goes through its CPU. That's on purpose.

**Don't cable the two switches together.** Spanning tree is off on the router's bridges, so it would make a loop.

| Zyxel port | Goes to | Untagged | Tagged |
|---|---|---|---|
| 1 | Access point | 10 | 20, 40, 50, 60, 70 |
| 2–7 | Not set up | 1 (goes nowhere) | - |
| 8 | Router `eth3` | - | 10, 20, 40, 50, 60, 70 |

## Addresses

| Range | Use |
|---|---|
| `.1` | Router |
| `.2`–`.9` | Network gear |
| `.10`–`.49` | Physical servers |
| `.100` and up | On MGMT and SERVERS, VMs: the last octet is the Proxmox VM ID |

### MGMT (10)

| Address | Host |
|---|---|
| `10.67.10.1` | Router, `gw.infra.sus.cx` |
| `10.67.10.2` | `sw1`, `sw1.infra.sus.cx` |
| `10.67.10.4` | Access point 1, `ap1.infra.sus.cx` |
| `10.67.10.5` | Access point 2, `ap2.infra.sus.cx` |
| `10.67.10.9` | Wi-Fi controller, `wifi.infra.sus.cx` |
| `10.67.10.11` | `amogusserver` (Proxmox) |
| `10.67.10.12` | `sussy2` (Proxmox, ZFS storage) |
| `10.67.10.13` | `mogus3` (Proxmox) |
| `10.67.10.20` | `amogusserver`'s iDRAC |
| `10.67.10.111` | `ts-router-1` |
| `10.67.10.112` | `ts-router-2` |
| `10.67.10.113` | `metrics` |
| `10.67.10.200` | Zyxel switch (from DHCP, so it could change) |

### SERVERS (20)

| Address | Host |
|---|---|
| `10.67.20.100` | `external0` |
| `10.67.20.101` | `sftpgo` |
| `10.67.20.102` | `internal0` |
| `10.67.20.103` | `games` |

### CAMERAS (70)

| Address | Host |
|---|---|
| `10.67.70.50` | `camera1` |

## Getting in from outside

- **Public sites:** no ports are forwarded at home. `external0` dials out to `relay0` over WireGuard, and visitors come in through there.
- **Everything else:** over Tailscale. `ts-router-1` and `ts-router-2` both advertise MGMT, SERVERS, HOME and IOT, so one can go down.

## DNS

- **On Tailscale:** both `ts-router`s answer DNS. They send names like `git.parkalex.dev` straight to the local address instead of through `relay0` (`modules/ts-router/dns.nix`).
- **At home:** the router answers DNS. It asks the `ts-router`s for `pve.sus.cx` and public DNS for everything else.
- **`infra.sus.cx`:** ordinary public records in Cloudflare that point to private addresses.
