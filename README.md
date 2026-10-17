# AD at home

A learning repo: run Active Directory, DNS and DHCP on Windows Server 2025 on
the Proxmox node (`pve-root`, 10.0.4.10), and eventually let it hand out
DHCP to the 10.0.4.0/24 network instead of UniFi.

## Network today

| Thing | Who does it now | Target |
|---|---|---|
| Gateway / routing | UniFi, 10.0.4.1 | unchanged |
| DHCP for 10.0.4.0/24 | UniFi | DC01 (10.0.4.200), pool .6-.254, existing devices reserved |
| LAN DNS | UniFi | DC01 (forwards to 1.1.1.1 / 9.9.9.9) |
| Tailnet split DNS (`vm.gavinf.com`, ...) | CoreDNS on the homecloud VM | unchanged |
| Tailnet split DNS for `ad.gavinf.com` | DC01 (10.0.4.200) | done |

## Reaching it over Tailscale

- `pve` is a subnet router for `10.0.4.0/24` (`tailscale set --advertise-routes=10.0.4.0/24`,
  IP forwarding on, route approved in the admin console).
- Tailscale DNS has a custom nameserver `10.0.4.200`, restricted to `ad.gavinf.com`,
  so only AD names go to DC01.

## VMs

| VMID | Name | Role | Disk / RAM |
|---|---|---|---|
| 600 | dc01 | Windows Server 2025 Eval: AD DS, DNS, DHCP | 80 GB / 8 GB |

## How DC01 gets built (the 30-second version)

`proxmox/create-dc01.sh` runs from my Mac and does three things over SSH:

1. Takes `autounattend.xml`, an answer file that pre-answers every question
   Windows Setup would normally ask (disk, edition, hostname, password), and
   burns it onto a tiny ISO.
2. Creates an empty VM on Proxmox with two virtual CDs inserted: the Windows
   Server ISO and the answer-file ISO.
3. Powers it on. Windows Setup finds the answer file and installs itself;
   15 minutes later there's a Windows Server login screen.

No clicking through an installer, and rebuilding is one command.

## Steps

1. ✅ **Install Windows Server 2025** — done by `proxmox/create-dc01.sh`
   (unattended, see above).
2. Give DC01 a static IP (10.0.4.200) and reserve it in UniFi.
3. Install AD DS and promote DC01 to the first domain controller of a new
   forest, `ad.gavinf.com`. Steps 2 and 3 are `windows/configure-dc01.ps1`,
   run on DC01.
4. Look at the DNS that AD created (zones, SRV records, forwarders).
5. Install and authorize DHCP; build the scope and reverse DNS zone
   (`windows/configure-dhcp.ps1`, scope starts switched off).
6. Cut over: turn off UniFi DHCP, turn on the DC01 scope, renew a client.
7. Join a client to the domain; users, groups, OUs, Group Policy.

Notes for each step go in `docs/`.

## ISOs on the Proxmox host (`local:iso`)

- `WinServer2025-eval.iso`: Microsoft's 180-day evaluation,
  <https://go.microsoft.com/fwlink/?linkid=2293312&clcid=0x409&culture=en-us&country=us>

The eval runs 180 days; `slmgr /rearm` extends it (up to 5 times).
