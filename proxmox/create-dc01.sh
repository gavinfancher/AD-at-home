#!/usr/bin/env bash
# Create DC01 on Proxmox and install Windows Server 2025 with nobody at the keyboard.
#
#   proxmox/create-dc01.sh
#
# Run from the Mac. It SSHes to the `pve` host (see ~/.ssh/config), which must
# already have the Windows ISO in local:iso (see README). ADMIN_PASSWORD comes
# from .env in the repo root (copy .env.example), or from the environment.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
[ -f "$here/../.env" ] && source "$here/../.env"

: "${ADMIN_PASSWORD:?set ADMIN_PASSWORD in .env (upper, lower, digit, symbol; no & < > characters)}"

PVE=pve
VMID=600
WIN_ISO=WinServer2025-eval.iso
ANSWER_ISO=dc01-autounattend.iso

# 1. Put the password into the answer file and burn it to a tiny ISO on the host.
sed "s|@ADMIN_PASSWORD@|${ADMIN_PASSWORD}|g" "$here/autounattend.xml" |
  ssh "$PVE" "set -e; d=\$(mktemp -d); cat > \$d/autounattend.xml;
    genisoimage -quiet -J -r -o /var/lib/vz/template/iso/$ANSWER_ISO \$d;
    rm -rf \$d"

# 2. Create the VM: 4 cores, 8 GB RAM, an empty 80 GB disk, a NIC on the home
#    LAN (vmbr0), and two CD drives (Windows + answer file). The SATA disk and
#    Intel NIC are devices Windows has drivers for out of the box. `--cpu host`
#    passes the real CPU through; with Proxmox's generic default CPU the
#    Windows installer reboots in a loop right after its logo.
ssh "$PVE" qm create "$VMID" \
  --name dc01 \
  --ostype win11 \
  --cpu host --cores 4 --memory 8192 \
  --sata0 local-lvm:80 \
  --net0 e1000e,bridge=vmbr0 \
  --ide2 "local:iso/$WIN_ISO,media=cdrom" \
  --ide0 "local:iso/$ANSWER_ISO,media=cdrom" \
  --boot "'order=sata0;ide2'" \
  --onboot 1

# 3. Power on. The disk is empty, so it boots the Windows DVD, and Setup finds
#    the answer file and does the rest (about 10-15 minutes, a few reboots).
ssh "$PVE" qm start "$VMID"

echo "DC01 is installing. Watch it in the Proxmox console (VM $VMID)."
echo "When it shows the login screen, remove the ISO that holds the password:"
echo "  ssh $PVE 'qm set $VMID --delete ide0 && rm /var/lib/vz/template/iso/$ANSWER_ISO'"
