# macOS test VM and MDM (Jamf Now)

A macOS VM on my Mac (UTM) as a test client for the domain and for MDM. MDM
enrollment does **not** finish in this VM; this page records why, how it was
diagnosed, and what to use instead.

**Status (2026-11-08):** the VM enrolls to the "User Approved" stage, then
stalls, because the VM can't get an Apple push token. Not fixable from Jamf or
the network.

| Thing | Value |
|---|---|
| Host | Apple silicon Mac, macOS 27 |
| VM app | UTM (Apple Virtualization backend) |
| VM | `macOS-test-1`, macOS 27.2 (26B123), model `VirtualMac2,1` |
| Local admin | `localadmin` |
| MDM | Jamf Now, user-initiated enrollment (`mdm-na1.jamfcloud.com`) |

---

## Building the VM

1. UTM → **+** → **Virtualize → macOS**, let UTM download the installer.
2. "Would you like to install macOS?" → **OK** (only erases the VM's own new disk).
3. Setup Assistant: skip Apple Account, create local admin `localadmin`, skip the rest.
4. Network: the default **Shared** mode is fine. The VM doesn't need to be on
   10.0.4.0/24; it reaches DC01 through the host's Tailscale route (`pve` is the
   subnet router, split DNS sends `ad.gavinf.com` to 10.0.4.200). In the VM set
   DNS `10.0.4.200` and search domain `ad.gavinf.com` if lookups fail.

## Enrolling in Jamf Now

1. Jamf Now needs its Apple push (APNs) certificate set up first.
2. In the VM, open the Jamf Now enrollment link in **Safari** (other browsers
   download the profile without offering to install it).
3. **System Settings → General → Device Management** → install the profile,
   enter the admin password.

Check how far it got:

```bash
profiles status -type enrollment
```

`MDM enrollment: Yes (User Approved)` means the Mac side is done. The device
only finishes in Jamf once the Mac sends Jamf its **push token** and answers the
first inventory command, which Jamf sends via Apple push.

---

## Why it stalls: no push token

### What was checked

| Check | Command | Result |
|---|---|---|
| Enrollment state | `profiles status -type enrollment` | Yes (User Approved) |
| Reach Apple push | `nc -vz 1-courier.push.apple.com 5223` | succeeded |
| Reach Apple activation | `nc -vz albert.apple.com 443` | succeeded |
| Clock | `date` | correct |
| Serial / model | `system_profiler SPHardwareDataType \| grep -E "Model Identifier\|Serial"` | `VirtualMac2,1`, valid serial |
| Push token | `log show --last 1h --info --predicate 'process == "mdmclient"' \| grep -i publicToken` | `publicToken from apsd: (null)` |
| Push daemon | `log show --last 1h --predicate 'process == "apsd"' \| grep -iE "connect\|fail\|cert"` | `Connected on 0 interfaces.` |
| Restart push daemon | `sudo killall apsd`, wait, recheck token | still `(null)` |
| **Apple Account sign-in** | System Settings → Sign in | **fails** |

### What it means

`apsd` (Apple's push daemon) never connects to Apple, even though the network
reaches Apple fine. Push, like Apple Account sign-in, needs the device to prove
its identity to Apple. This VM can't, so sign-in fails and `apsd` never gets a
token. Without a token Jamf has no way to reach the Mac, so enrollment never
completes. MDM is push-driven, so nothing else (profiles, commands, inventory)
works either.

The many `Fault` lines in the `apsd` log ("Unexpected nilling of connection",
"ultra constrained topics") are normal noise and show up on healthy Macs too.

**Quick test for any Mac VM:** if Apple Account sign-in fails, MDM won't work in it.

---

## What to use instead

For MDM (Jamf Now / Jamf Pro / Intune):
1. **A fresh VM in the latest UTM**, enrolled before anything else. Free; may
   still fail, since every macOS VM on Apple silicon uses Apple's Virtualization
   framework and the same identity requirement.
2. **Tart** (free) or **Parallels** (paid). Same Apple framework underneath, so
   run the Apple Account sign-in test first.
3. **A physical Mac.** Always works, and closest to a real company.

Without MDM, the VM is still useful for:
- **AD bind:** System Settings → Users & Groups → Network Account Server →
  Join → `ad.gavinf.com` (or Directory Utility).
- **Kerberos SSO extension:** build the profile in iMazing Profile Editor
  (Single Sign-On Extensions → Kerberos, realm `AD.GAVINF.COM`, domains
  `ad.gavinf.com`, `.ad.gavinf.com`), then double-click the `.mobileconfig` to
  install it by hand. `klist` shows the ticket after signing in.
- **Drive-mount script:** test the login script by hand before an MDM runs it.
