#!/bin/bash
# Maakt een test-VM met Debian-ISO. Draai dit op node S1, daar staat de ISO.

set -e

VMID=905
VMNAME="test-vm"
STORAGE="Vmpool"
ISOSTORAGE="local"
ISO="debian-13.7.0-amd64-netinst.iso"
BRIDGE="vmbr0"

# Controleert het hele cluster, want qm status ziet alleen VM's op deze node
if ! pvesh get /cluster/nextid --vmid "$VMID" &>/dev/null; then
    echo "error: VMID $VMID is al in gebruik in het cluster."
    echo "Kies een andere VMID."
    exit 1
fi

echo "VMID $VMID is vrij."
echo "Debian VM aanmaken..."

# Maakt de VM met geheugen, cores en netwerk
qm create "$VMID" \
    --name "$VMNAME" \
    --memory 2048 \
    --cores 2 \
    --net0 "virtio,bridge=$BRIDGE" \
    --scsihw virtio-scsi-pci

echo "10 GB disk aanmaken..."
qm set "$VMID" --scsi0 "$STORAGE:10"

echo "Debian ISO koppelen..."
qm set "$VMID" --ide2 "$ISOSTORAGE:iso/$ISO,media=cdrom"

echo "Bootvolgorde instellen..."
qm set "$VMID" --boot "order=ide2;scsi0"

echo "VM configuratie:"
qm config "$VMID"

echo ""
echo "VM $VMID is aangemaakt."
echo "Start met: qm start $VMID"
