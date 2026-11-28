# AD at home

A learning repo: run Active Directory, DNS and DHCP on Windows Server 2025 on
the Proxmox node (`pve`, 10.0.4.10), and eventually let it hand out
DHCP to the 10.0.4.0/24 network instead of UniFi.

**This repo gives machines their jobs; it doesn't make them.** New VMs come from
[homecloud](../homecloud) (Windows Server 2025 and Windows 11 Enterprise templates: Administrator
password, RDP, ping and SSH ready). Everything after that lives here: promoting a domain
controller, DNS, DHCP, joining the domain, file shares, users, GPOs.

## Network today

| Thing | Who does it now | Target |
|---|---|---|
| Gateway / routing | UniFi, 10.0.4.1 | unchanged |
| DHCP for 10.0.4.0/24 | UniFi | DC01 (10.0.4.200), pool .6-.254, existing devices reserved |
| LAN DNS | UniFi | DC01 (forwards to 1.1.1.1 / 9.9.9.9) |
| Tailnet split DNS (`vm.gavinf.com`, ...) | CoreDNS on the homecloud VM | unchanged |
| Tailnet split DNS for `ad.gavinf.com` | DC01 (10.0.4.200) | done |
| Web UI names `*.ui.gavinf.com` | nothing | DC01 zone `ui.gavinf.com`, `*` → Caddy (10.0.4.61) |

## Reaching it over Tailscale

- `pve` is a subnet router for `10.0.4.0/24` (`tailscale set --advertise-routes=10.0.4.0/24`,
  IP forwarding on, route approved in the admin console).
- Tailscale DNS has a custom nameserver `10.0.4.200`, restricted to `ad.gavinf.com`,
  so only AD names go to DC01.

## VMs

| VMID | Name | Role | Disk / RAM |
|---|---|---|---|
| 600 | dc01 | Windows Server 2025 Eval: AD DS, DNS, DHCP | 80 GB / 8 GB |
| 601 | ws01 | Windows 11 Enterprise Eval: domain-joined workstation | 64 GB / 8 GB |
| 602 | ws02 | same, a second workstation | 64 GB / 8 GB |
| 610 | fs01 | Windows Server 2025 Eval: file server | 60 GB OS + 100 GB data / 8 GB |

These four were built before homecloud could make Windows VMs, by scripts in `proxmox/` (in git
history, removed in favor of homecloud). To make a new one: homecloud → New VM → the Server 2025
or Windows 11 template, then the steps below. A second data disk, like fs01's, gets added in
the Proxmox UI (Hardware → Add → Hard Disk).

## Steps

1. ✅ **Install Windows Server 2025** — today: homecloud, Windows Server 2025 template.
2. Give DC01 a static IP (10.0.4.200) and reserve it in UniFi.
3. Install AD DS and promote DC01 to the first domain controller of a new
   forest, `ad.gavinf.com`. Steps 2 and 3 are `windows/configure-dc01.ps1`,
   run on DC01.
4. Look at the DNS that AD created (zones, SRV records, forwarders).
5. Install and authorize DHCP; build the scope and reverse DNS zone
   (`windows/configure-dhcp.ps1`, scope starts switched off).
6. Cut over: turn off UniFi DHCP, turn on the DC01 scope, renew a client.
   Prep first: Ubuntu hosts must send their MAC as the DHCP client ID or they
   miss their reservations (`ansible/dhcp-identifier.yml`). Full runbook:
   [`docs/dhcp-cutover.md`](docs/dhcp-cutover.md).
7. Join a client to the domain; users, groups, OUs, Group Policy.
8. ✅ Sync AD to Entra ID with Entra Connect (`docs/entra-connect-gui.md`).
9. HTTPS for web UIs: a `ui.gavinf.com` zone on DC01 with one `*` → 10.0.4.61
   record, so Caddy's `*.ui.gavinf.com` cert serves names like `pve.ui.gavinf.com`.
   Runbook and checklist: [`docs/ui-zone-https-gui.md`](docs/ui-zone-https-gui.md).

Notes for each step go in `docs/`. To run PowerShell on DC01 from the Mac
(`ssh dc01 ...`), see [`docs/dc01-ssh-gui.md`](docs/dc01-ssh-gui.md).

## Evaluation licenses

The ISOs and templates live in homecloud. Server eval runs 180 days; `slmgr /rearm` extends it
(up to 5 times). The Windows 11 Enterprise eval runs 90 days.
