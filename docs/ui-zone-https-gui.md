# `ui.gavinf.com` zone + HTTPS for web UIs, by mouse

Gives every non-k8s web UI a real, browser-trusted HTTPS name like
`https://pve.ui.gavinf.com` instead of `https://10.0.4.10:8006` and a
certificate warning. The design is in `homelab/caddy/README.md`; this is the
hands-on runbook. The DC01 parts are done in the GUI with mouse and keyboard,
and the Mac parts are a few commands.

## Status: done (2026-11-25)

Every step below is complete. `*.ui.gavinf.com` is live: Caddy at 10.0.4.61 holds the Let's Encrypt
wildcard, DC01's `ui.gavinf.com` zone sends every name there, Tailscale routes the zone to DC01, and
`https://pve.ui.gavinf.com` serves Proxmox with a trusted cert.

The same day the plan grew past the original scope: Caddy now also hands every name it doesn't serve itself
to Traefik on homek8s, so the k8s apps moved to `*.ui.gavinf.com` too (`nextup.ui`, `argocd.ui`,
`grafana.ui`, `speed.ui`), and the old `*.k8s.ad.gavinf.com` names were retired, including the `*.k8s`
record in `ad.gavinf.com` (see Part 8 of `dns-dhcp-gui.md`). Details: homelab `caddy/README.md` and
homek8s `docs/tls.md`.

One gotcha from that day: the caddy VM is also on Tailscale and must **not** accept subnet routes, or its
replies to the LAN go into the tunnel and every `*.ui` site goes dark (homelab `caddy/README.md`).

This page is kept as the record of how it was set up, and as the runbook for a rebuild.

## Checklist

Do these in order. Each one has a section below.

- [x] Caddy + Cloudflare plugin installed on `caddy` (10.0.4.61)
- [x] **A. Mac:** Cloudflare token (`caddy/set-token.sh`), then deploy the new Caddyfile and wait for the `*.ui.gavinf.com` cert (2026-11-25: obtained in ~13s, valid to 2027-02-24)
- [x] **B. Mac:** check TLS with `curl --resolve` (works before any DNS exists): `ok 200 verify=0`
- [x] **C. DC01:** create the `ui.gavinf.com` forward lookup zone (no dynamic updates). 2026-11-25, via PowerShell
- [x] **D. DC01:** add the `*` → `10.0.4.61` wildcard record
- [x] **E. DC01:** check the zone answers (`dig @10.0.4.200 anything.ui.gavinf.com` → 10.0.4.61; `pve.ad` still 10.0.4.10)
- [x] **F. Tailscale admin console:** split DNS route for `ui.gavinf.com` → `10.0.4.200`
- [x] **G. Mac:** end-to-end test, open `https://pve.ui.gavinf.com` in a browser (`200 verify=0`; opened in the browser)
- [x] **H.** update bookmarks, then remove the old `*.ad.gavinf.com` pieces (the dashboard at gavinf.com/dash links the `.ui` names; the `pve-ui` / `proxy` records in `ad.gavinf.com` never existed, and `caddy.ad.gavinf.com` is the VM's own registration, which stays)

## How the pieces fit together

```
browser ── pve.ui.gavinf.com? ──► DC01 DNS, zone ui.gavinf.com: * A 10.0.4.61
   │
   └── https ──► caddy (VM "proxy", 10.0.4.61)  cert: *.ui.gavinf.com (Let's Encrypt)
                   ├─ pve.ui.gavinf.com    ──► https://10.0.4.10:8006
                   ├─ proxy.ui.gavinf.com  ──► "ok" (TLS smoke test)
                   └─ anything else        ──► connection closed
```

- **Two zones, two jobs.** `ad.gavinf.com` holds *machines* (ssh, rdp, AD's
  own records). `ui.gavinf.com` holds *web pages* only. So `pve.ad.gavinf.com`
  is the host and `pve.ui.gavinf.com` is its web UI.
- **One `*` record, never per-service records.** Adding a service later only
  means editing the Caddyfile. DC01 isn't touched again.
- **Why a separate zone:** a wildcard in `ad.gavinf.com` would answer for any
  name AD didn't register, right next to the SRV and `_msdcs` records. A
  zone that holds nothing but web UIs can have a wildcard safely.
- **Why no dynamic updates:** so no DHCP client or domain member can register
  itself into the zone and override the wildcard.
- **The cert never touches DC01.** Caddy proves it owns the name by writing a
  TXT record in Cloudflare (DNS-01). DC01 only needs to send browsers to
  `10.0.4.61`.

| Thing | Value |
|---|---|
| Zone | `ui.gavinf.com` |
| Wildcard record | `*` → `10.0.4.61` (the proxy / Caddy VM) |
| DC01 | `10.0.4.200` |
| Replication scope | all DNS servers on DCs in the **forest** |
| Dynamic updates | **none** |

---

## A. Deploy the Caddyfile (Mac)

Caddy runs on the VM `caddy` at `10.0.4.61` (Ubuntu 26.04, IP reserved). It
was installed with `caddy/install-caddy.sh` on 2026-11-25. That's apt Caddy
v2.11.9, swapped for a build with the Cloudflare DNS plugin.
`homelab/caddy/Caddyfile` serves only `*.ui.gavinf.com`. The old
`*.ad.gavinf.com` site never ran on this VM, so it was dropped.

**First, the Cloudflare token (you, not an agent: hidden prompt):**
Cloudflare → **My Profile → API Tokens → Create Token** → **Edit zone DNS**
template → Zone Resources: **Include / Specific zone / `gavinf.com`** →
**Continue to summary → Create Token**. Save it in the password manager. Then:

```sh
cd ~/port/projects/homelab && caddy/set-token.sh
```

The Mac has to reach `10.0.4.61`: be on the LAN, or have Tailscale up with the
`10.0.4.0/24` route.

```sh
cd ~/port/projects/homelab
caddy/deploy.sh                                   # validates first; a bad file is never swapped in
ssh ubuntu@10.0.4.61 sudo journalctl -u caddy -f  # wait for "certificate obtained successfully" for *.ui.gavinf.com
```

Ctrl-C out of the log once the cert shows up (usually under a minute).

## B. Check TLS before touching DNS (Mac)

`--resolve` pins the name to the proxy's IP, so this works with no DNS
records yet. There's no `-k`, so curl checks the cert the way a browser does.

```sh
curl -sS --resolve proxy.ui.gavinf.com:443:10.0.4.61 \
  -w ' %{http_code} verify=%{ssl_verify_result}\n' https://proxy.ui.gavinf.com
# expect: ok 200 verify=0
```

If this fails, stop and fix Caddy first (see **Troubleshooting**). DNS can't
fix a cert problem.

---

## C. Create the forward lookup zone (DC01)

Log in to DC01 as `AD\Administrator`.

1. **Server Manager → Tools → DNS.** DNS Manager opens.
2. In the left pane, expand **DC01**. **Right-click Forward Lookup Zones →
   New Zone…**
3. **Welcome** page: **Next**.
4. **Zone Type:** choose **Primary zone**. Keep **Store the zone in Active
   Directory (available only if DNS server is a writeable domain controller)**
   checked. **Next**.
5. **Active Directory Zone Replication Scope:** choose **To all DNS servers
   running on domain controllers in this forest: ad.gavinf.com**. **Next**.
   (Same scope as the reverse zone. Today there's only one DC, so it matters
   later, when a second DC exists.)
6. **Zone Name:** type `ui.gavinf.com` exactly: no trailing dot, not
   `ui.ad.gavinf.com`. **Next**.
7. **Dynamic Update:** choose **Do not allow dynamic updates**. This is the
   one choice that differs from the other zones. **Next**.
8. **Finish**.

`ui.gavinf.com` now sits under **Forward Lookup Zones** next to
`ad.gavinf.com` and `_msdcs.ad.gavinf.com`. Click it: it only has the
**SOA** and **NS** records, both pointing at `dc01.ad.gavinf.com`.

**Double-check the setting:** right-click `ui.gavinf.com` → **Properties** →
**General** tab. **Type** should be *Active Directory-Integrated* and
**Dynamic updates** should be *None*. **Cancel**.

## D. Add the wildcard record (DC01)

1. **Right-click `ui.gavinf.com` → New Host (A or AAAA)…**
2. Fill in:
   - **Name:** `*` (just the asterisk). The FQDN box below shows
     `*.ui.gavinf.com.`
   - **IP address:** `10.0.4.61`
   - Leave **Create associated pointer (PTR) record** **unchecked**. A PTR
     for `*` means nothing, and `10.0.4.61` should reverse-resolve to the
     proxy's real hostname, not a wildcard.
3. **Add Host**. A popup says the record was created: **OK**, then **Done**.

The zone now shows a `*` **Host (A)** → `10.0.4.61`.

That's the only DNS change, ever. New web UIs are covered by the wildcard.

## E. Check it answers (DC01)

Open **PowerShell** on DC01 (Start → type `powershell` → Enter):

```powershell
Resolve-DnsName anything.ui.gavinf.com -Server 127.0.0.1   # → 10.0.4.61
Resolve-DnsName pve.ui.gavinf.com      -Server 127.0.0.1   # → 10.0.4.61
Resolve-DnsName ui.gavinf.com          -Server 127.0.0.1   # → SOA only, no A: normal
Resolve-DnsName pve.ad.gavinf.com      -Server 127.0.0.1   # → 10.0.4.10, still the host
```

The third result is expected: a wildcard doesn't cover the zone name itself.
Nothing needs `ui.gavinf.com` bare.

The same zone and record in PowerShell, for a rebuild (don't run it now, the
GUI already made them):

```powershell
Add-DnsServerPrimaryZone     -Name ui.gavinf.com -ReplicationScope Forest -DynamicUpdate None
Add-DnsServerResourceRecordA -ZoneName ui.gavinf.com -Name "*" -IPv4Address 10.0.4.61
```

---

## F. Tailscale split DNS (browser, admin console)

Tailscale clients only send `ad.gavinf.com` to DC01 today. Add a second route
so they send `ui.gavinf.com` there too.

1. <https://login.tailscale.com/admin/dns> → **Nameservers → Add nameserver →
   Custom…**
2. **Nameserver:** `10.0.4.200`.
3. Turn on **Restrict to domain** (split DNS), domain `ui.gavinf.com`.
4. **Save**. The list shows two `10.0.4.200` routes: `ad.gavinf.com` and
   `ui.gavinf.com`.

**LAN clients (no Tailscale):** they only find the zone if their DNS server is
DC01, which is true only **after the DHCP cutover** (README step 6). Until
then, UniFi hands out DNS on the LAN and `*.ui.gavinf.com` won't resolve
there. Use Tailscale on the device for now.

## G. End-to-end test (Mac)

```sh
dscacheutil -q host -a name pve.ui.gavinf.com     # → 10.0.4.61 (what the OS resolver sees)
curl -sS -o /dev/null -w '%{http_code} verify=%{ssl_verify_result}\n' https://pve.ui.gavinf.com
# expect: 200 verify=0
```

Then open <https://pve.ui.gavinf.com> in a browser: a padlock with no warning
and the Proxmox login. Open a VM's **Console** too. noVNC runs over
websockets, and that's the part that breaks first if proxying is wrong.

If `dscacheutil` returns nothing, check that Tailscale is connected and the
route from F was saved, then flush the cache:
`sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder`.

## H. Finish the migration

1. Update bookmarks to `https://pve.ui.gavinf.com`.
2. **DC01 → DNS → `ad.gavinf.com`:** delete the **`pve-ui`** CNAME
   (right-click → **Delete** → **Yes**). Delete the **`proxy`** A record only if
   it was added by hand. If the proxy VM registers its own hostname, leave it.
3. The Caddyfile already has no `*.ad.gavinf.com` site. Nothing to do.
4. Tick the README step, and drop the "planned" wording from
   `homelab/README.md` and `homelab/caddy/README.md`.

---

## Adding a web UI later

Only the Caddyfile changes. Add a pair inside the `*.ui.gavinf.com` site,
then run `caddy/deploy.sh`:

```caddy
@name host name.ui.gavinf.com
handle @name {
    reverse_proxy 10.0.4.X:PORT     # by IP, never a ui.gavinf.com name
}
```

There's no DNS record and no new cert. The wildcard covers both.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Caddy log: *timed out waiting for record to fully propagate* | the `resolvers 1.1.1.1 8.8.8.8` line is missing from the `tls` block |
| Caddy log: 403 / *invalid request headers* from Cloudflare | token wrong or can't edit the `gavinf.com` zone; `caddy/set-token.sh` |
| `curl` connects, then the connection closes | the name has no `@name`/`handle` in the Caddyfile (the catch-all `abort`) |
| Name doesn't resolve on the Mac | Tailscale split DNS route (F), or the Mac uses UniFi DNS on the LAN (pre-cutover) |
| Resolves on DC01 but a domain PC gets the wrong answer | `ipconfig /flushdns` on the client |
| Browser shows a cert for `*.ad.gavinf.com` | you went to an old `-ui` name; use `<name>.ui.gavinf.com` |
| Proxmox loads but the console is blank | websocket problem; check `journalctl -u caddy` on the proxy |

## Known gaps

- **DC01 down = names down.** The proxy and Proxmox are still up, but nothing
  resolves `*.ui.gavinf.com`. Fallback: `https://10.0.4.10:8006`.
- **Proxy down = every UI down.** Same fallback.
- Every Let's Encrypt cert shows up in public certificate transparency logs.
  The wildcard only reveals `*.ui.gavinf.com`, not the service names.
