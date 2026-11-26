#!/usr/bin/env bash
# Create FS01, a Windows Server 2025 file server, installed with nobody at the keyboard.
#
#   proxmox/create-fs01.sh
#
# Run from the Mac, like create-dc01.sh. It reuses DC01's answer file
# (autounattend.xml: Server 2025 Standard with Desktop Experience) and only
# swaps the computer name. The local Administrator password is ADMIN_PASSWORD
# from .env, same as DC01.
#
# Two disks: sata0 is the OS (C:), sata1 is an empty data disk for the shares.
# Keeping shares off C: means the OS can be rebuilt without touching the data.
# Bring it online in Windows (Disk Management, or Initialize-Disk / New-Partition).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
[ -f "$here/../.env" ] && source "$here/../.env"

: "${ADMIN_PASSWORD:?set ADMIN_PASSWORD in .env (upper, lower, digit, symbol; no & < > characters)}"

PVE=pve
VMID=610          # 600 is dc01, 601-609 are left for clients
NAME=fs01
WIN_ISO=WinServer2025-eval.iso
ANSWER_ISO=$NAME-autounattend.iso

# Never touch a VM that's already there.
if ssh "$PVE" qm status "$VMID" >/dev/null 2>&1; then
  echo "VM $VMID already exists on $PVE; not touching it." >&2
  exit 1
fi

# 1. Fill in the password and computer name, burn the answer file to a tiny ISO.
sed -e "s|@ADMIN_PASSWORD@|${ADMIN_PASSWORD}|g" \
    -e "s|<ComputerName>DC01</ComputerName>|<ComputerName>FS01</ComputerName>|" \
    "$here/autounattend.xml" |
  ssh "$PVE" "set -e; d=\$(mktemp -d); cat > \$d/autounattend.xml;
    genisoimage -quiet -J -r -o /var/lib/vz/template/iso/$ANSWER_ISO \$d;
    rm -rf \$d"

# 2. Create the VM. Same shape as DC01 (BIOS boot, SATA + e1000e for inbox
#    drivers, --cpu host to dodge the installer reboot loop), plus a 100 GB
#    data disk. A file server mostly waits on disk, so 2 cores / 4 GB is plenty.
ssh "$PVE" qm create "$VMID" \
  --name "$NAME" \
  --ostype win11 \
  --cpu host --cores 2 --memory 4096 \
  --sata0 local-lvm:60 \
  --sata1 local-lvm:100 \
  --net0 e1000e,bridge=vmbr0 \
  --ide2 "local:iso/$WIN_ISO,media=cdrom" \
  --ide0 "local:iso/$ANSWER_ISO,media=cdrom" \
  --boot "'order=sata0;ide2'" \
  --onboot 1

# 3. Power on. Setup takes about 10-15 minutes and a few reboots.
ssh "$PVE" qm start "$VMID"

echo "FS01 is installing. Watch it in the Proxmox console (VM $VMID)."
echo "When it shows the login screen, remove the ISO that holds the password:"
echo "  ssh $PVE 'qm set $VMID --delete ide0 && rm /var/lib/vz/template/iso/$ANSWER_ISO'"
