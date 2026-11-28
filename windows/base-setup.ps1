# The base setup homecloud gives new Windows VMs, for the ones made before it (dc01, ws01, ws02,
# fs01): ping allowed, IPv6 off, no sound, SSH as an admin with the Mac's key (landing in
# PowerShell), and the VirtIO guest tools. Safe to run again.
#
# Run in Terminal (Admin) / PowerShell as administrator on the machine. Easiest: on the Mac,
#   pbcopy < windows/base-setup.ps1
# then paste into the admin PowerShell window (RDP passes the clipboard through).
# Log: C:\Windows\Temp\base-setup.log

Start-Transcript C:\Windows\Temp\base-setup.log
$ProgressPreference = 'SilentlyContinue'   # progress bars make downloads crawl

# Answer ping, from anywhere, on every profile. (The built-in rule only covers the Private and
# Public profiles and the local subnet, so a domain-joined machine never answered the Mac.)
if (-not (Get-NetFirewallRule -Name Ping-In -ErrorAction SilentlyContinue)) {
  New-NetFirewallRule -Name Ping-In -DisplayName 'Ping (ICMPv4 echo)' -Direction Inbound -Protocol ICMPv4 `
    -IcmpType 8 -Action Allow -Profile Any | Out-Null
}

# IPv4 only, except on a domain controller: Microsoft doesn't recommend turning IPv6 off there.
if ((Get-CimInstance Win32_ComputerSystem).DomainRole -lt 4) {
  Disable-NetAdapterBinding -Name * -ComponentID ms_tcpip6
}

# Server 2025 already has OpenSSH. Windows 11 gets Microsoft's MSI from GitHub (seconds),
# pinned and checked by hash, instead of the optional feature (Windows Update, very slow).
if (-not (Get-Service sshd -ErrorAction SilentlyContinue)) {
  $msi = "$env:TEMP\openssh.msi"
  Invoke-WebRequest -UseBasicParsing -OutFile $msi -Uri 'https://github.com/PowerShell/Win32-OpenSSH/releases/download/10.4.0.0p1-Preview/OpenSSH-Win64-v10.4.0.0.msi'
  if ((Get-FileHash $msi -Algorithm SHA256).Hash -eq '788D8643464A01EB63640A2FD746F9ED23D106B5A901A35F88DC8CD40E446AC9') {
    Start-Process msiexec.exe -Wait -ArgumentList '/i', $msi, '/qn'
  } else {
    throw 'The OpenSSH MSI does not match its checksum; not installing it'
  }
}
Set-Service sshd -StartupType Automatic
Start-Service sshd

# The Mac's key. Windows only reads admins' keys from this one file, and only if no one but
# Administrators and SYSTEM can read it.
$keys = "$env:ProgramData\ssh\administrators_authorized_keys"
Set-Content -Path $keys -Encoding ascii -Value 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF1WilHLdRuxd4ZxJi1SKalgBgR7EaAHHaTDWgMxO+UH gavin@gavin-macbook-pro.localdomain'
icacls $keys /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F'

# Land in PowerShell, not cmd.exe.
if (-not (Test-Path HKLM:\SOFTWARE\OpenSSH)) { New-Item -Path HKLM:\SOFTWARE\OpenSSH | Out-Null }
New-ItemProperty -Path HKLM:\SOFTWARE\OpenSSH -Name DefaultShell -PropertyType String -Force `
  -Value "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" | Out-Null

# Port 22 in the firewall.
if (-not (Get-NetFirewallRule -Name OpenSSH-Server-In-TCP -ErrorAction SilentlyContinue)) {
  New-NetFirewallRule -Name OpenSSH-Server-In-TCP -DisplayName 'OpenSSH SSH Server (sshd)' `
    -Direction Inbound -Protocol TCP -LocalPort 22 -Action Allow | Out-Null
}
# Server 2025's own rule only covers the Private profile; domain-joined and fresh machines are on
# Domain or Public.
Set-NetFirewallRule -Name OpenSSH-Server-In-TCP -Enabled True -Profile Any

# No sound, ever. The VMs have no sound card; this stops RDP playing Windows' sounds too.
Stop-Service Audiosrv, AudioEndpointBuilder -Force
Set-Service Audiosrv -StartupType Disabled
Set-Service AudioEndpointBuilder -StartupType Disabled

# The VirtIO guest tools (Balloon service for real memory numbers, QEMU guest agent for the IP),
# if they're not in yet: needs the virtio-win ISO in a CD drive, and the guest agent turned on in
# Proxmox (Options -> QEMU Guest Agent, then a full stop/start).
if (-not (Get-Service QEMU-GA -ErrorAction SilentlyContinue)) {
  $d = Get-PSDrive -PSProvider FileSystem | Where-Object { Test-Path ($_.Root + 'virtio-win-guest-tools.exe') } |
    Select-Object -First 1
  if ($d) { Start-Process -Wait ($d.Root + 'virtio-win-guest-tools.exe') -ArgumentList '/install','/passive','/norestart' }
  else { Write-Warning 'No virtio-win disc in a CD drive; skipping the guest tools' }
}

Stop-Transcript
Write-Host "Done: ping on, IPv6 off (not on a DC), sound off, SSH on, guest tools in. From the Mac: ssh $($env:COMPUTERNAME.ToLower())" -ForegroundColor Green
