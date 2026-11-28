# The base setup homecloud gives new Windows VMs, for the ones made before it (dc01, ws01, ws02,
# fs01): SSH as an admin with the Mac's key, landing in PowerShell; and no sound. Safe to run
# again. (IPv6 is left on: Microsoft doesn't recommend turning it off on a domain controller.)
#
# Run in Terminal (Admin) / PowerShell as administrator on the machine. Easiest: on the Mac,
#   pbcopy < windows/base-setup.ps1
# then paste into the admin PowerShell window (RDP passes the clipboard through).
# Log: C:\Windows\Temp\base-setup.log

Start-Transcript C:\Windows\Temp\base-setup.log
$ProgressPreference = 'SilentlyContinue'   # progress bars make downloads crawl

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
Enable-NetFirewallRule -Name OpenSSH-Server-In-TCP

# No sound, ever. The VMs have no sound card; this stops RDP playing Windows' sounds too.
Stop-Service Audiosrv, AudioEndpointBuilder -Force
Set-Service Audiosrv -StartupType Disabled
Set-Service AudioEndpointBuilder -StartupType Disabled

Stop-Transcript
Write-Host "Done: SSH on, sound off. From the Mac: ssh $($env:COMPUTERNAME.ToLower())" -ForegroundColor Green
