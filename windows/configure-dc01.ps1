# Turn DC01 into the first domain controller of a brand-new AD forest.
#
# Run on DC01 in an Administrator PowerShell (paste it in, or save and run it).
# It asks for one password up front, then reboots by itself when done.
$ErrorActionPreference = 'Stop'

$IP      = '10.0.4.200'      # DC01's fixed address
$Gateway = '10.0.4.1'       # UniFi
$Domain  = 'ad.gavinf.com'  # a subdomain of a domain I own, so it never clashes with the internet
$NetBIOS = 'AD'             # short name, as in AD\Administrator

# Directory Services Restore Mode password: AD's "break glass" login. Asked
# first because changing the IP drops an RDP session; the script keeps going.
$dsrm = Read-Host -AsSecureString 'DSRM password (reusing the admin one is fine for a lab)'

# 1. Static IP. A DC's address must never change, since every client finds
#    the domain through it. DNS points at public resolvers for now; promotion
#    turns these into forwarders and points DC01 at itself.
$nic = Get-NetAdapter | Where-Object Status -eq Up | Select-Object -First 1
Set-NetIPInterface -InterfaceIndex $nic.ifIndex -Dhcp Disabled
Get-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false
Get-NetRoute -InterfaceIndex $nic.ifIndex -DestinationPrefix 0.0.0.0/0 -ErrorAction SilentlyContinue | Remove-NetRoute -Confirm:$false
New-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress $IP -PrefixLength 24 -DefaultGateway $Gateway | Out-Null
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses 1.1.1.1, 9.9.9.9

# 2. Install the AD DS role, then create the forest with DNS on this server.
#    -Force answers "yes" to the confirmation, and it reboots when finished.
Install-WindowsFeature AD-Domain-Services -IncludeManagementTools
Install-ADDSForest -DomainName $Domain -DomainNetbiosName $NetBIOS -InstallDns `
  -SafeModeAdministratorPassword $dsrm -Force
