# DNS and DHCP on DC01, by mouse

The same setup as `windows/configure-dhcp.ps1`, done through the Windows GUI
so you can see where everything lives. It covers README steps 4–6.

**Before you start:** DC01 is already promoted (`configure-dc01.ps1` ran), and
you're logged in as `AD\Administrator`. If you already ran the DHCP script,
most of this exists; walk through it anyway to see where each piece shows up.

The values used throughout:

| Thing | Value |
|---|---|
| Domain | `ad.gavinf.com` |
| DC01 | `10.0.4.200` |
| Gateway (UniFi) | `10.0.4.1` |
| Network | `10.0.4.0/24` |
| DHCP pool | `10.0.4.6` – `10.0.4.254` |
| Public DNS forwarders | `1.1.1.1`, `9.9.9.9` |

Both consoles open from **Server Manager → Tools** (top right): **DNS** and
**DHCP**.

---

## Part 1: Look at the DNS that AD created

Promotion installed DNS and built the zones for you. Nothing to create here
yet, just learn the layout.

1. **Server Manager → Tools → DNS.** DNS Manager opens.
2. In the left pane, expand **DC01 → Forward Lookup Zones**. You'll see two zones:
   - **`ad.gavinf.com`**: the domain. Click it; there's an **A** record for
     `dc01` → `10.0.4.200`, plus the SOA and NS records.
   - **`_msdcs.ad.gavinf.com`**: records clients use to *find* a domain controller.
3. Expand **`ad.gavinf.com → _tcp`**. The **SRV** records (`_ldap`,
   `_kerberos`, `_kpasswd`, `_gc`) all point at `dc01.ad.gavinf.com`. This
   is how a computer joining the domain finds the DC; if these are missing,
   domain joins fail.

### Check the forwarders

Forwarders are where DC01 sends questions it can't answer itself (anything
that isn't `ad.gavinf.com`, like `google.com`).

1. In the left pane, **right-click DC01 → Properties**.
2. Open the **Forwarders** tab. You should see `1.1.1.1` and `9.9.9.9`
   (promotion copied them from the NIC settings).
3. If they're missing: click **Edit…**, type `1.1.1.1`, press Enter, type
   `9.9.9.9`, press Enter, click **OK**.
4. Leave **Use root hints if no forwarders are available** checked. Click **OK**.

---

## Part 2: Create the reverse DNS zone

Forward lookup turns a name into an IP. Reverse lookup turns `10.0.4.x` back
into a name, which makes logs and `nslookup` output readable.

1. In DNS Manager, **right-click Reverse Lookup Zones → New Zone…**
2. **Welcome** page: **Next**.
3. **Zone Type:** choose **Primary zone**, keep **Store the zone in Active
   Directory** checked. **Next**.
4. **Active Directory Zone Replication Scope:** choose **To all DNS servers
   running on domain controllers in this forest: ad.gavinf.com**. **Next**.
5. **Reverse Lookup Zone Name:** choose **IPv4 Reverse Lookup Zone**. **Next**.
6. **Network ID:** type `10.0.4`. The zone name below fills in as
   `4.0.10.in-addr.arpa` (the IP backwards; that's normal). **Next**.
7. **Dynamic Update:** choose **Allow only secure dynamic updates**. **Next**.
8. **Finish**.

---

## Part 3: Install the DHCP role

1. **Server Manager → Manage → Add Roles and Features.**
2. **Before You Begin:** **Next**.
3. **Installation Type:** **Role-based or feature-based installation**. **Next**.
4. **Server Selection:** **DC01** is selected. **Next**.
5. **Server Roles:** check **DHCP Server**. A popup asks to add the management
   tools; click **Add Features**. **Next**.
6. **Features:** **Next**.
7. **DHCP Server:** (just an info page) **Next**.
8. **Confirmation:** **Install**. Wait for it to finish, then **Close**.

### Finish the post-install setup (authorize it in AD)

A DHCP server in a domain won't hand out any leases until AD authorizes it.
That stops someone plugging in a rogue DHCP server.

1. In Server Manager, click the **yellow flag** at the top.
2. Click **Complete DHCP configuration**.
3. **Description:** **Next**.
4. **Authorization:** choose **Use the following user's credentials**; it
   shows `AD\Administrator`. Click **Commit**.
5. Both lines should say **Done**: *Security group creation* and *Authorizing
   DHCP server*. Click **Close**.
6. Restart the service so it picks up the new groups: **Tools → DHCP**,
   **right-click dc01.ad.gavinf.com → All Tasks → Restart**.

In the DHCP console, the **IPv4** icon should show a green check. A red down
arrow means it isn't authorized; right-click the server → **Authorize**.

---

## Part 4: Create the scope (switched OFF)

A scope is the pool of addresses DHCP hands out plus the settings that go with
them. We build it **inactive** because two DHCP servers on one network fight;
UniFi has to be turned off first (Part 7).

1. **Tools → DHCP.** Expand **dc01.ad.gavinf.com**.
2. **Right-click IPv4 → New Scope…** **Next**.
3. **Scope Name:** Name `10.0.4.0/24`. **Next**.
4. **IP Address Range:**
   - Start IP address: `10.0.4.6`
   - End IP address: `10.0.4.254`
   - Length: `24` (Subnet mask fills in as `255.255.255.0`)
   - **Next**.
5. **Add Exclusions and Delay:** leave empty (the reservations in Part 5
   protect the in-use IPs). **Next**.
6. **Lease Duration:** keep **8 days**. **Next**.
7. **Configure DHCP Options:** **Yes, I want to configure these options now**. **Next**.
8. **Router (Default Gateway):** type `10.0.4.1`, click **Add**. **Next**.
9. **Domain Name and DNS Servers:**
   - Parent domain: `ad.gavinf.com`
   - Under IP address, make sure `10.0.4.200` is in the list (type it and
     **Add** if not). Remove anything else.
   - **Next**.
10. **WINS Servers:** leave empty. **Next**.
11. **Activate Scope:** choose **No, I will activate this scope later**. **Next**.
12. **Finish**.

The new **Scope [10.0.4.0] 10.0.4.0/24** has a red down arrow. That means
inactive, which is what we want for now.

Check **Scope → Scope Options**: you should see **003 Router**,
**006 DNS Servers** and **015 DNS Domain Name**.

---

## Part 5: Add reservations

A reservation pins a device's MAC address to an IP, so existing machines keep
their current addresses and nothing else gets handed those IPs.

1. Expand **Scope [10.0.4.0]**. **Right-click Reservations → New Reservation…**
2. Fill in one device:
   - Reservation name: `pve`
   - IP address: `10.0.4.10`
   - MAC address: `78-20-51-0e-12-41`
   - Supported types: **Both**
3. Click **Add**. The form clears; enter the next one. When done, **Close**.

| Name | IP | MAC |
|---|---|---|
| pve | 10.0.4.10 | 78-20-51-0e-12-41 |
| k8s-cp | 10.0.4.20 | bc-24-11-16-2a-0b |
| k8s-w1 | 10.0.4.21 | e4-e7-49-48-a8-d2 |
| k8s-w2 | 10.0.4.22 | c4-65-16-a6-ec-9a |
| k8s-w3 | 10.0.4.23 | b0-0c-d1-5c-ce-d0 |
| homecloud | 10.0.4.50 | bc-24-11-49-36-82 |
| wishly | 10.0.4.51 | bc-24-11-70-ab-a5 |
| pixie | 10.0.4.130 | bc-24-11-5d-66-79 |
| dc01 | 10.0.4.200 | bc-24-11-46-55-2f |

To find a device's MAC: UniFi Network → **Client Devices** → click the device.

### Ubuntu VMs ignore their reservation

Windows DHCP matches reservations on the client identifier (option 61) when
the client sends one. Ubuntu (netplan/systemd-networkd) sends a DUID-based
identifier instead of its MAC, so it never matches and gets a random pool
address. Check on DC01: in **Address Leases**, its Unique ID is a long
`ff-...` string instead of a MAC.

Fix on each Ubuntu VM. Don't edit `50-cloud-init.yaml` (cloud-init rewrites
it); add an override file, which netplan merges on top:

```bash
sudo tee /etc/netplan/99-dhcp-identifier.yaml >/dev/null <<'EOF'
network:
  version: 2
  ethernets:
    ens18:
      dhcp-identifier: mac
EOF
sudo chmod 600 /etc/netplan/99-dhcp-identifier.yaml
sudo netplan apply && sudo networkctl renew ens18
```

Then delete the old lease on DC01 (**Address Leases → right-click → Delete**).
For VMs cloned from one template, also give each a unique machine-id
(`sudo truncate -s 0 /etc/machine-id` on the template, then reboot), or
they all send the same identifier.

---

## Part 6: Turn on conflict detection

Before leasing an address, DC01 pings it once. If something answers, it skips
that IP. Cheap insurance during the switch from UniFi.

1. **Right-click IPv4 → Properties.**
2. **Advanced** tab. Set **Conflict detection attempts** to `1`.
3. **OK**.

---

## Part 7: Cut over from UniFi

Do these two steps back to back. In between, nobody hands out new leases, but
existing ones keep working, so there's no rush.

1. **Turn off UniFi DHCP:** UniFi Network → **Settings → Networks** → click
   the network for `10.0.4.0/24` → under **DHCP**, set **DHCP Mode** to
   **None** → **Apply Changes**.
2. **Turn on the DC01 scope:** in the DHCP console, **right-click
   Scope [10.0.4.0] → Activate**. The red arrow goes away.

### Test it with one client

On a Mac on the LAN: **System Settings → Network → (Wi-Fi or Ethernet) →
Details… → TCP/IP → Renew DHCP Lease**. Then check the **DNS** tab shows
`10.0.4.200`.

On a Windows client: **Settings → Network & internet → (adapter) → Hardware
properties** to see the IP and DNS server; to renew, unplug/replug or toggle
the adapter off and on.

Back on DC01:
- **DHCP → Scope → Address Leases** shows the client.
- **DNS → Reverse Lookup Zones → 4.0.10.in-addr.arpa** gains a PTR record
  for Windows clients (Macs don't register themselves by default).

### If something breaks: roll back

1. DHCP console: **right-click the scope → Deactivate**.
2. UniFi: set **DHCP Mode** back to **DHCP Server**, **Apply Changes**.
3. Renew the lease on the client.

---

## Part 8: Wildcard record for Kubernetes

> **Retired on 2026-11-25.** k8s apps are now `<name>.ui.gavinf.com`: the `ui.gavinf.com` zone sends every name
> to Caddy (10.0.4.61), which hands k8s names to Traefik (`ui-zone-https-gui.md`). The `*.k8s` record below was
> removed with:
>
> ```powershell
> Remove-DnsServerResourceRecord -ZoneName ad.gavinf.com -Name "*.k8s" -RRType A -Force
> ```
>
> The empty `k8s` folder under `ad.gavinf.com` can be deleted too. The rest of this part is kept as history.

A wildcard sends every name under `k8s.ad.gavinf.com` (`argocd.k8s…`,
`grafana.k8s…`, and so on) to the cluster at `10.0.4.20`, so new services
don't need their own DNS records.

1. In DNS Manager, **right-click `ad.gavinf.com` → New Domain…**, type `k8s`,
   click **OK**. A `k8s` folder appears under the zone.
2. **Right-click `k8s` → New Host (A or AAAA)…**
   - Name: `*`
   - IP address: `10.0.4.20`
   - Leave **Create associated pointer (PTR) record** unchecked (a PTR for
     `*` means nothing).
   - Click **Add Host**, then **Done**.

The `k8s` folder now shows a `*` **Host (A)** record → `10.0.4.20`.

The same thing in PowerShell:

```powershell
Add-DnsServerResourceRecordA -ZoneName "ad.gavinf.com" -Name "*.k8s" -IPv4Address "10.0.4.20"
```

How it behaves:
- `k8s.ad.gavinf.com` itself is **not** covered. If you need it, add an A
  record inside `k8s` with the name left blank ("same as parent folder").
- An explicit record wins. If you later create `foo` under `k8s`, that
  record answers for `foo.k8s.ad.gavinf.com` instead of the wildcard.
- Deeper names match too: `a.b.k8s.ad.gavinf.com` gets `10.0.4.20` unless a
  `b` node exists under `k8s`.

Test it from any client:

```powershell
Resolve-DnsName test123.k8s.ad.gavinf.com -Server 10.0.4.200
```
