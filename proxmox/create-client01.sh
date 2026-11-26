#!/usr/bin/env bash
# Create CLIENT01 on Proxmox and install Windows 11 with nobody at the keyboard.
# It's the workstation that gets joined to ad.gavinf.com.
#
#   proxmox/create-client01.sh
#
# Run from the Mac, like create-dc01.sh. The `pve` host must already have the
# Windows 11 Enterprise evaluation ISO in local:iso (see README). The local
# Administrator password is "password" unless CLIENT_ADMIN_PASSWORD is set;
# fine for a throwaway lab client, never for the DC.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
[ -f "$here/../.env" ] && source "$here/../.env"

CLIENT_ADMIN_PASSWORD=${CLIENT_ADMIN_PASSWORD:-password}

PVE=pve
VMID=602
WIN_ISO=Win11-Enterprise-eval.iso
ANSWER_ISO=client02-autounattend.iso

# 1. Put the password into the answer file and burn it to a tiny ISO on the host.
sed "s|@ADMIN_PASSWORD@|${CLIENT_ADMIN_PASSWORD}|g" "$here/autounattend-client01.xml" |
  ssh "$PVE" "set -e; d=\$(mktemp -d); cat > \$d/autounattend.xml;
    genisoimage -quiet -J -r -o /var/lib/vz/template/iso/$ANSWER_ISO \$d;
    rm -rf \$d"

# 2. Create the VM. Windows 11 refuses to install without UEFI + Secure Boot
#    (OVMF firmware, an EFI disk with Microsoft's keys pre-enrolled) and a
#    TPM 2.0 (a virtual one, stored on tpmstate0), on the q35 machine type.
#    The rest matches DC01: SATA disk and Intel NIC for inbox drivers, and
#    `--cpu host` to avoid the installer's reboot loop.
ssh "$PVE" qm create "$VMID" \
  --name client01 \
  --ostype win11 \
  --machine q35 \
  --bios ovmf \
  --efidisk0 local-lvm:1,efitype=4m,pre-enrolled-keys=1 \
  --tpmstate0 local-lvm:1,version=v2.0 \
  --cpu host --cores 4 --memory 8192 \
  --sata0 local-lvm:64 \
  --net0 e1000e,bridge=vmbr0 \
  --ide2 "local:iso/$WIN_ISO,media=cdrom" \
  --ide0 "local:iso/$ANSWER_ISO,media=cdrom" \
  --boot "'order=sata0;ide2'"

# 3. Power on. Under UEFI the Windows DVD shows "Press any key to boot from CD
#    or DVD" for a few seconds and gives up if nobody does, so press Enter for
#    it a few times. Extra presses land before Setup is listening and do nothing.
ssh "$PVE" "qm start $VMID; for i in \$(seq 1 15); do sleep 1; qm sendkey $VMID ret; done"

echo "CLIENT01 is installing. Watch it in the Proxmox console (VM $VMID)."
echo "If it sits at a UEFI shell or 'no bootable device', press Enter in the"
echo "console right after a reset: ssh $PVE qm reset $VMID"
echo "When it shows the login screen (Administrator / $CLIENT_ADMIN_PASSWORD), remove the answer ISO:"
echo "  ssh $PVE 'qm set $VMID --delete ide0 && rm /var/lib/vz/template/iso/$ANSWER_ISO'"
