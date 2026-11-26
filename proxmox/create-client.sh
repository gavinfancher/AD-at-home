#!/usr/bin/env bash
# Create a Windows 11 client VM on Proxmox, installed with nobody at the keyboard.
# These are the workstations that get joined to ad.gavinf.com.
#
#   proxmox/create-client.sh 1     # CLIENT01, VMID 601
#   proxmox/create-client.sh 2     # CLIENT02, VMID 602
#
# Run from the Mac, like create-dc01.sh. The `pve` host must already have the
# Windows 11 Enterprise evaluation ISO in local:iso (see README). The local
# Administrator password is "password" unless CLIENT_ADMIN_PASSWORD is set;
# fine for a throwaway lab client, never for the DC.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
[ -f "$here/../.env" ] && source "$here/../.env"

CLIENT_ADMIN_PASSWORD=${CLIENT_ADMIN_PASSWORD:-password}

n=${1:?usage: create-client.sh <number>, e.g. 1 for CLIENT01}
NAME=$(printf 'client%02d' "$n")          # VM name
COMPUTER_NAME=$(echo "$NAME" | tr a-z A-Z) # Windows computer name, unique in AD
VMID=$((600 + n))                          # 600 is dc01

PVE=pve
WIN_ISO=Win11-Enterprise-eval.iso
ANSWER_ISO=$NAME-autounattend.iso

# Never touch a VM that's already there.
if ssh "$PVE" qm status "$VMID" >/dev/null 2>&1; then
  echo "VM $VMID already exists on $PVE; not touching it." >&2
  exit 1
fi

# 1. Put the password and computer name into the answer file and burn it to a
#    tiny ISO on the host.
sed -e "s|@ADMIN_PASSWORD@|${CLIENT_ADMIN_PASSWORD}|g" \
    -e "s|@COMPUTER_NAME@|${COMPUTER_NAME}|g" "$here/autounattend-client.xml" |
  ssh "$PVE" "set -e; d=\$(mktemp -d); cat > \$d/autounattend.xml;
    genisoimage -quiet -J -r -o /var/lib/vz/template/iso/$ANSWER_ISO \$d;
    rm -rf \$d"

# 2. Create the VM. Windows 11 refuses to install without UEFI + Secure Boot
#    (OVMF firmware, an EFI disk with Microsoft's keys pre-enrolled) and a
#    TPM 2.0 (a virtual one, stored on tpmstate0), on the q35 machine type.
#    The rest matches DC01: SATA disk and Intel NIC for inbox drivers, and
#    `--cpu host` to avoid the installer's reboot loop.
ssh "$PVE" qm create "$VMID" \
  --name "$NAME" \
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

echo "$COMPUTER_NAME is installing. Watch it in the Proxmox console (VM $VMID)."
echo "If it sits at a UEFI shell or 'no bootable device', press Enter in the"
echo "console right after a reset: ssh $PVE qm reset $VMID"
echo "When it shows the login screen (Administrator / \$CLIENT_ADMIN_PASSWORD), remove the answer ISO:"
echo "  ssh $PVE 'qm set $VMID --delete ide0 && rm /var/lib/vz/template/iso/$ANSWER_ISO'"
