# Make DC01 the DHCP server for 10.0.4.0/24, and add reverse DNS for it.
#
# Run on DC01 after configure-dc01.ps1, logged in as AD\Administrator.
# The scope is created switched OFF: two DHCP servers on one subnet fight, so
# turn off UniFi's DHCP for this network first, then run the last line below.
$ErrorActionPreference = 'Stop'

$Domain  = 'ad.gavinf.com'
$DC      = '10.0.4.200'
$Gateway = '10.0.4.1'

# 1. Install DHCP and authorize it in AD. A DHCP server in a domain refuses to
#    hand out leases until AD says it's allowed to (stops rogue DHCP servers).
Install-WindowsFeature DHCP -IncludeManagementTools
Add-DhcpServerInDC -DnsName "dc01.$Domain" -IPAddress $DC
Add-DhcpServerSecurityGroup
Restart-Service DHCPServer
# Tell Server Manager the post-install setup is done (clears its yellow flag).
Set-ItemProperty HKLM:\SOFTWARE\Microsoft\ServerManager\Roles\12 -Name ConfigurationState -Value 2

# 2. The scope: .6-.254, matching UniFi (.1-.5 stay free for UniFi gear). Clients get the
#    UniFi gateway as their router and DC01 as their DNS server.
Add-DhcpServerv4Scope -Name '10.0.4.0/24' -StartRange 10.0.4.6 -EndRange 10.0.4.254 `
  -SubnetMask 255.255.255.0 -State InActive
Set-DhcpServerv4OptionValue -ScopeId 10.0.4.0 -Router $Gateway -DnsServer $DC -DnsDomain $Domain
# Ping an address before leasing it, in case a device is already using it.
Set-DhcpServerSetting -ConflictDetectionAttempts 1

# Reservations: each existing device keeps its current IP, matched by MAC.
# Windows matches -ClientId against the DHCP client identifier, not the hardware
# address, so Ubuntu hosts need `dhcp-identifier: mac` first (ansible/dhcp-identifier.yml).
# That also stops the server leasing these IPs to anything else.
$reservations = @(
  @{ IP = '10.0.4.10';  MAC = '78-20-51-0e-12-41'; Name = 'pve' }
  @{ IP = '10.0.4.20';  MAC = 'bc-24-11-16-2a-0b'; Name = 'k8s-cp' }
  @{ IP = '10.0.4.21';  MAC = 'e4-e7-49-48-a8-d2'; Name = 'k8s-w1' }
  @{ IP = '10.0.4.22';  MAC = 'c4-65-16-a6-ec-9a'; Name = 'k8s-w2' }
  @{ IP = '10.0.4.23';  MAC = 'b0-0c-d1-5c-ce-d0'; Name = 'k8s-w3' }
  @{ IP = '10.0.4.50';  MAC = 'bc-24-11-49-36-82'; Name = 'homecloud' }
  @{ IP = '10.0.4.51';  MAC = 'bc-24-11-70-ab-a5'; Name = 'wishly' }
  @{ IP = '10.0.4.130'; MAC = 'bc-24-11-5d-66-79'; Name = 'pixie' }
  @{ IP = '10.0.4.200'; MAC = 'bc-24-11-46-55-2f'; Name = 'dc01' }
)
foreach ($r in $reservations) {
  Add-DhcpServerv4Reservation -ScopeId 10.0.4.0 -IPAddress $r.IP -ClientId $r.MAC -Name $r.Name
}

# 3. Reverse DNS zone, so 10.0.4.x addresses look up to names, not just names to IPs.
Add-DnsServerPrimaryZone -NetworkId 10.0.4.0/24 -ReplicationScope Forest

Write-Host "Done. After UniFi DHCP is off for 10.0.4.0/24, switch the scope on with:"
Write-Host "  Set-DhcpServerv4Scope -ScopeId 10.0.4.0 -State Active"
