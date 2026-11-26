# DHCP cutover: UniFi → DC01

README step 6. Moves DHCP for 10.0.4.0/24 from the UniFi gateway to DC01, so AD
owns addressing and DNS registration for the LAN. Rollback takes two clicks.

## Why the reservations didn't work the first time

The scope and reservations in `windows/configure-dhcp.ps1` are keyed on MAC
address. UniFi matches reservations by the hardware address in the DHCP packet,
so Ubuntu hosts got their fixed IPs there. Windows DHCP matches `-ClientId`
against the **client identifier** (option 61) instead, and Ubuntu's
systemd-networkd doesn't send its MAC there. It sends a DUID built from
`/etc/machine-id`. So on DC01 no Ubuntu host matched its reservation, and each
one got a random address from the pool.

(The same identifier caused homecloud's "every clone gets the same IP" bug:
clones shared a machine-id, so they sent the same DUID.)

The fix: `dhcp-identifier: mac` in netplan on every Ubuntu host. Then they send
`01:<mac>`, which is what Windows expects. Windows clients already do this.

## Before: prep (no risk, do any time)

1. **Fill the inventory gaps.** Add `postgres` to `ansible/inventory.ini` (its IP
   isn't written down anywhere yet). Check that `proxy` is Ubuntu with an `ubuntu` user.
2. **Change the client ID on every Ubuntu host:**
   ```bash
   cd ansible
   ansible-playbook dhcp-identifier.yml --check   # dry run
   ansible-playbook dhcp-identifier.yml
   ```
   It goes one host at a time, checks that the lease file now shows `CLIENTID=01<mac>`,
   and prints a reservation line for each host.
3. **Update the reservations.** Compare the printed lines with `$reservations`
   in `configure-dhcp.ps1`. Add `postgres` and `proxy` (both missing today),
   and remove `homecloud` (.50) and `wishly` (.51) if those VMs no longer exist.
   On DC01, add the new ones:
   ```powershell
   Add-DhcpServerv4Reservation -ScopeId 10.0.4.0 -IPAddress 10.0.4.x -ClientId aa-bb-cc-dd-ee-ff -Name host
   Get-DhcpServerv4Reservation -ScopeId 10.0.4.0
   ```
4. **New machines need the setting too.** Add `dhcp-identifier: mac` to the
   Pixie autoinstall network config and to homecloud's cloud-init, or new hosts will miss
   their reservations.
5. **Confirm DC01 is static** (`Get-NetIPConfiguration`: 10.0.4.200, with DNS
   pointing at itself or 127.0.0.1). It can't get its address from itself.
6. **The day before:** drop UniFi's DHCP lease time for the network to 1 hour,
   so clients come back quickly whichever way things go.

## During: the cutover (~15 minutes, when nobody's on a call)

1. UniFi → Settings → Networks → the 10.0.4.0/24 network → DHCP mode: **None**.
2. On DC01:
   ```powershell
   Set-DhcpServerv4Scope -ScopeId 10.0.4.0 -State Active
   ```
3. Renew **one** client first and check it:
   - Ubuntu: `sudo networkctl renew <iface>`, then `ip -4 addr` and `resolvectl status`
     (DNS should now be 10.0.4.200)
   - Windows: `ipconfig /release; ipconfig /renew`
   - On DC01: `Get-DhcpServerv4Lease -ScopeId 10.0.4.0` shows it at its reserved IP
4. Renew the rest, the k8s nodes last and one at a time. Then
   `kubectl get nodes -o wide` should show the same addresses as before.
5. Phone or laptop: forget the Wi-Fi network and rejoin, then check that the internet works and
   `nslookup dc01.ad.gavinf.com` resolves.

## Rollback

1. On DC01: `Set-DhcpServerv4Scope -ScopeId 10.0.4.0 -State InActive`
2. UniFi: DHCP mode back to **DHCP Server**.
3. Renew clients, or wait out the 1-hour lease.

Never have both servers active on the subnet: they hand out conflicting leases.

## After

- Put UniFi's lease time back (or set DC01's: `Set-DhcpServerv4Scope -LeaseDuration 8.00:00:00`).
- Check DNS registration: `Get-DnsServerResourceRecord -ZoneName ad.gavinf.com`
  and the reverse zone should now hold the DHCP clients.
- Tick step 6 in the README.

## Known gap this creates

DC01 is now the only DHCP **and** DNS server for the house. If the VM or `pve`
goes down, new devices get no address and DNS stops for everyone, including
my roommate. Don't add 1.1.1.1 as a secondary DNS server to "fix" it: clients would
sometimes ask it for AD names and fail at random. The real fix is a second DC
with DHCP failover (`Add-DhcpServerv4Failover`). Until then, the rollback
above is the plan.
