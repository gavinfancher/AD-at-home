# Syncing AD to Entra ID, by mouse

Connects the on-prem `ad.gavinf.com` domain to a Microsoft Entra ID tenant, so
AD users can sign in to Microsoft cloud services (and later Intune, Jamf,
Platform SSO) as `user@ad.gavinf.com` with their normal AD password.

This is a "hybrid identity" setup: AD stays the source of truth, and
**Entra Connect Sync**, running on DC01, copies users and groups up to the
cloud every 30 minutes.

**Status (2026-11-07):** done and working. `gcf@ad.gavinf.com` synced and
signs in to myapps.microsoft.com with its AD password.

**Before you start:** DC01 is promoted and has internet access, and you have
a free Entra tenant (signing up for Azure with a personal Microsoft account
creates one, called "Default Directory").

The values used throughout:

| Thing | Value |
|---|---|
| Tenant | Default Directory, Entra ID Free |
| Tenant default domain | `gavinfancher02gmail.onmicrosoft.com` |
| Cloud admin | `admin@gavinfancher02gmail.onmicrosoft.com` (Global Administrator) |
| Verified custom domains | `gavinf.com`, `ad.gavinf.com` |
| On-prem domain | `ad.gavinf.com` (NetBIOS `AD`) |
| Sync server | DC01 (`10.0.4.200`) |
| Synced OU | `homelab` (and its `users`, `groups`, `computers` sub-OUs) |
| Sign-in method | Password Hash Synchronization |

Use the Entra admin center at **entra.microsoft.com**, not the Azure portal.
Menu paths below are from its left menu under **Entra ID**.

---

## Part 1: Create a cloud admin account

The personal Microsoft account (Gmail) that created the tenant counts as an
*external* user in it. The Entra Connect wizard won't accept that, so make an
account that lives in the tenant. This is **not** a new Azure account or
subscription, just a user inside the existing directory, and it's free.

1. Sign in to entra.microsoft.com with the personal account.
2. **Entra ID → Users → + New user → Create new user.**
3. **Basics** tab:
   - User principal name: `admin`, domain dropdown
     `gavinfancher02gmail.onmicrosoft.com`
   - Display name: `Lab Admin`
   - Password: untick **Auto-generate**, set your own.
4. **Assignments** tab: **+ Add role** → **Global Administrator**.
5. **Review + create → Create.**
6. In a private browser window, sign in to entra.microsoft.com as
   `admin@gavinfancher02gmail.onmicrosoft.com`. It forces a password change
   and Microsoft Authenticator (MFA) setup.

Use this account for everything below. Keep the personal account for Azure
billing and subscriptions.

---

## Part 2: Verify the domain

Proves to Microsoft that you own `gavinf.com`, so users can have
`@ad.gavinf.com` sign-in names in the cloud.

1. **Entra ID → Domain names** (near the bottom of the menu) →
   **+ Add custom domain** → `gavinf.com` → **Add domain**.
2. Entra shows a TXT record: name `@`, value `MS=ms########`. Leave the page open.
3. In gavinf.com's **public** DNS (wherever the domain is hosted), add a
   **TXT** record: name `@`, content the `MS=ms...` value, TTL auto.
4. Check it's live from any machine:
   ```bash
   dig TXT gavinf.com +short
   ```
5. Back in Entra, **Verify**. If it fails, wait 5–10 minutes and retry.
6. **+ Add custom domain** → `ad.gavinf.com`. As a subdomain of a verified
   domain it verifies immediately, no extra record.

Leave the TXT record in place. The internal `ad.gavinf.com` zone on DC01 is
unaffected; the public record only proves ownership.

> Don't click **Entra ID → Domain services**. That's Entra Domain Services,
> a paid, Microsoft-hosted domain controller. It bills as soon as you create it
> and isn't needed when you run your own AD.

---

## Part 3: Prepare AD

Only the `homelab` OU gets synced, which keeps `Administrator`, service
accounts and built-in objects on-prem.

```
ad.gavinf.com
├── Builtin, Computers, Users, ...   (not synced)
└── homelab                          (synced)
    ├── computers
    ├── groups
    └── users
```

1. On DC01: **Server Manager → Tools → Active Directory Users and Computers**.
2. Users to sync go in **homelab → users**, groups in **homelab → groups**.
   New user: right-click the OU → **New → User**, logon name e.g. `gcf`,
   dropdown **@ad.gavinf.com**.
3. Every synced user needs a UPN ending in `@ad.gavinf.com`. Check in the
   user's **Account** tab, or all at once:
   ```powershell
   Get-ADUser -SearchBase "OU=homelab,DC=ad,DC=gavinf,DC=com" -Filter * | ft SamAccountName, UserPrincipalName
   ```
   A blank UPN would sync as `user@gavinfancher02gmail.onmicrosoft.com`; fix
   it by picking `@ad.gavinf.com` in the **Account** tab.
4. Keep privileged accounts (Domain Admins) **out** of `homelab`, so they
   never sync to the cloud.

Current synced user: `gavin test` (`gcf@ad.gavinf.com`).

---

## Part 4: Install Entra Connect Sync on DC01

In production this gets its own server; on DC01 is supported and fine for a
lab. DC01 needs Windows Server 2016+, internet access and at least 4 GB RAM
(it installs a small SQL database).

### Download

On DC01, open **Edge** (IE's security settings block the download), sign in
to entra.microsoft.com as the cloud admin, then **Entra ID → Entra Connect →
Connect Sync → Download Microsoft Entra Connect**. Run the `.msi`.

### The wizard

1. **Welcome:** tick the license agreement → **Continue**.
2. **Express Settings:** **Customize** (Express syncs every OU and hides the options).
3. **Install required components:** leave all boxes unticked → **Install**.
4. **User sign-in:** **Password Hash Synchronization**. Leave **Enable single
   sign-on** unticked. **Next**.
5. **Connect to Microsoft Entra ID:** the cloud admin + MFA. **Next**.
6. **Connect your directories:** Forest `ad.gavinf.com` → **Add Directory**
   → **Create new AD account** → `AD\Administrator` + password → **OK** →
   **Next**. The wizard creates its own low-privilege sync account
   (`MSOL_xxxxxxxx`) in AD; Administrator's credentials aren't stored.
7. **Microsoft Entra sign-in configuration:** `ad.gavinf.com` shows
   **Verified**; User principal name = `userPrincipalName`. **Next**.
8. **Domain and OU filtering:** **Sync selected domains and OUs** → untick
   everything → tick **homelab** only. **Next**.
9. **Uniquely identifying your users:** defaults. **Next**.
10. **Filter users and devices:** **Synchronize all users and devices**
    (the OU filter still applies). **Next**.
11. **Optional features:** only **Password hash synchronization** ticked.
    (Password writeback needs Entra ID P1.) **Next**.
12. **Ready to configure:** tick **Start the synchronization process when
    configuration completes** → **Install**.
13. **Configuration complete → Exit.**

**How long:** the **Configuring** screen normally takes 5–15 minutes; it
installs the sync engine and its database, creates the `MSOL_` account,
sets up both connectors and runs the first full sync. More than ~30 minutes
means it's stuck (see Troubleshooting).

---

## Part 5: Check it worked

Give it 2–5 minutes after the wizard closes.

- **Entra ID → Users:** `gavin test` (`gcf@ad.gavinf.com`) appears with
  **On-premises sync enabled: Yes**.
- **Entra ID → Groups:** groups from `homelab → groups` appear.
- **Sign-in test:** private window → **myapps.microsoft.com** → sign in as
  `gcf@ad.gavinf.com` with the **AD** password. An MFA setup prompt is normal.

Sync runs every 30 minutes. To push a change now, on DC01:

```powershell
Start-ADSyncSyncCycle -PolicyType Delta     # just changes
Start-ADSyncSyncCycle -PolicyType Initial   # everything (after changing OU filtering)
Get-ADSyncScheduler                         # next run time, whether sync is enabled
```

Synced users are edited **in AD**, not in Entra. Their names, passwords and
group memberships are read-only in the cloud.

---

## Troubleshooting

**Can't paste into DC01 over Windows App (Mac).**
1. Disconnect → right-click the DC01 tile → **Edit → Devices & Audio** →
   tick **Clipboard** → **Save** → reconnect.
2. Still broken: on DC01, Task Manager → **Details** → end `rdpclip.exe`,
   then **Win+R** → `rdpclip`. (Or sign out and reconnect.)
3. Inside the session paste with **Ctrl+V** (right-click in PowerShell).
4. To move files: **Edit → Folders → Redirect folders**; the Mac folder shows
   under **This PC** on DC01.

**Wizard stuck on Configuring for 30+ minutes.** Check the latest log in
`C:\ProgramData\AADConnect\` (`trace-*.log`) for the last step it reached.
Usual causes: no internet from DC01, low RAM, or a blocked MFA prompt.
Close the wizard and rerun **Azure AD Connect** from the Start menu; it
picks up where it left off.

**A user didn't sync.** It's outside `homelab`, has no UPN, or sync hasn't
run yet. Run `Start-ADSyncSyncCycle -PolicyType Delta`, then check
**Synchronization Service Manager** (Start menu) → **Operations** for errors
on the run.

**Change the OU filter or sign-in method later.** Start menu → **Azure AD
Connect** → **Configure** → **Customize synchronization options**.

---

## Next

- **Hybrid Entra join** for client01/client02: Entra Connect → Configure →
  **Configure device options** (needs the `homelab → computers` OU synced,
  which it is).
- **Intune** (needs a license or trial) for Windows and Mac management.
- **Jamf Pro / Platform SSO** for Macs, using Entra as the directory.

## Uses

- **Argo CD login** with AD accounts and AD groups: `homek8s/docs/argocd-sso.md`.
