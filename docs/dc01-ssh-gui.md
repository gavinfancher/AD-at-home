# SSH into DC01, by mouse

Turns on the SSH server that comes with Windows Server 2025, so the Mac (and
Claude) can run PowerShell on DC01 with a key, no password:

```
ssh dc01 Get-DhcpServerv4Scope
```

**Quick way, any of dc01 / ws01 / ws02 / fs01:** on the Mac run
`pbcopy < windows/base-setup.ps1`, then on the machine open **Terminal (Admin)** and paste. It does
steps 1-4 below in one go, and turns sound off (on Windows 11 it installs OpenSSH from Microsoft's MSI). The Mac side
(step 5) is already in `~/.ssh/config` for all four. The steps below are the same thing by mouse.

About 10 minutes. Steps 1-4 are on DC01 (Proxmox console or RDP), step 5 is
on the Mac.

## Checklist

- [ ] 1. DC01: turn on SSH
- [ ] 2. DC01: make the SSH service start on boot
- [ ] 3. DC01: add the Mac's key
- [ ] 4. DC01: make PowerShell the default shell
- [ ] 5. Mac: add `dc01` to `~/.ssh/config` and test

## 1. Turn on SSH

Server 2025 already has OpenSSH installed; it's just switched off.

1. Open **Server Manager** → **Local Server** (left side).
2. Find **Remote SSH Access** in the list. It says **Disabled**. Click the word
   **Disabled**.
3. Click **Enable** / **OK**.

This also opens port 22 in the Windows Firewall.

*If you don't see Remote SSH Access:* **Settings** → **System** →
**Optional features** → **View features** → search **OpenSSH Server** →
**Install**.

## 2. Start on boot

1. Press **Win + R**, type `services.msc`, Enter.
2. Double-click **OpenSSH SSH Server**.
3. **Startup type:** **Automatic**.
4. Click **Start** (if it isn't already running), then **OK**.

## 3. Add the Mac's key

Windows only reads keys for admin accounts from one file:
`C:\ProgramData\ssh\administrators_authorized_keys`.

1. **On the Mac**, copy the public key to the clipboard:
   ```
   pbcopy < ~/.ssh/macbook-pro-key.pub
   ```
2. **On DC01** (RDP passes the clipboard through), click **Start**, type
   `notepad`, right-click **Notepad** → **Run as administrator**.
3. Paste. It's one line starting with `ssh-ed25519` or `ssh-rsa`.
4. **File** → **Save As**:
   - Folder: `C:\ProgramData\ssh` (type it into the address bar; the folder is hidden)
   - **Save as type:** **All files (\*.\*)**
   - **File name:** `administrators_authorized_keys` (no `.txt`)
   - **Save**
5. Lock the file down. SSH ignores it if anyone other than Administrators and
   SYSTEM can read it. Right-click **Start** → **Terminal (Admin)**, paste:
   ```
   icacls C:\ProgramData\ssh\administrators_authorized_keys /inheritance:r /grant "Administrators:F" /grant "SYSTEM:F"
   ```
   It should say `Successfully processed 1 files`.

## 4. PowerShell as the default shell

Without this, SSH lands in old `cmd.exe`.

1. **Win + R** → `regedit` → Enter.
2. Go to `HKEY_LOCAL_MACHINE\SOFTWARE\OpenSSH` (paste it into the address bar at the top).
3. Right-click the empty right side → **New** → **String Value**.
4. Name it `DefaultShell`. Double-click it and set the value to:
   ```
   C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe
   ```
5. **OK**. No restart needed.

## 5. Mac: config and test

Add this to `~/.ssh/config` **above** the `Host *` line. SSH uses the first
`User` it finds, and `Host *` sets `ubuntu`:

```
Host dc01
  HostName dc01.ad.gavinf.com
  User administrator
```

(`administrator` is the domain admin. Use whichever admin account you log in with.)

Test:

```
ssh dc01 hostname                  # DC01
ssh dc01 Get-ADDomain              # ad.gavinf.com details
```

The first time it asks to trust the host key; type `yes`. It should never ask
for a password.

## If it doesn't work

- **Asks for a password:** the key file is wrong. Check it's named exactly
  `administrators_authorized_keys` (no `.txt`: in File Explorer turn on
  **View** → **Show** → **File name extensions**), and re-run the `icacls` line.
- **Connection refused / times out:** the service isn't running (step 2), or
  the firewall rule is missing: **Windows Defender Firewall with Advanced
  Security** → **Inbound Rules** → **OpenSSH SSH Server (sshd)** should be
  enabled.
- **Logs:** **Event Viewer** → **Applications and Services Logs** →
  **OpenSSH** → **Operational**.

## Later

Switch from the domain admin to a dedicated read-only account (member of
`DHCP Users`, with read access to DNS), so SSH can look but not change.
