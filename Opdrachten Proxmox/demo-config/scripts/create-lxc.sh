#!/bin/bash
# Maakt een test-LXC. Draai dit op node S1, daar staat de template.

set -euo pipefail

# Configuratie
CTID=906
HOSTNAME="test-lxc"
STORAGE="Vmpool"
DISK_SIZE="8"                     # GB
MEMORY="1024"                     # MB
CORES="2"
BRIDGE="vmbr0"
TEMPLATE="local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst"
IPADDRESS="dhcp"                  # Of statisch: 10.24.20.50/24,gw=10.24.20.1

# Controleert het hele cluster, want pct status ziet alleen containers op deze node
if ! pvesh get /cluster/nextid --vmid "${CTID}" &>/dev/null; then
    echo "Container ID ${CTID} is al in gebruik in het cluster. Kies een andere CTID."
    exit 1
fi

# Willekeurig rootwachtwoord in plaats van een vast wachtwoord in het script
ROOT_PASSWORD="$(openssl rand -base64 18)"

echo "Container ${CTID} aanmaken op '${STORAGE}'..."

# Maakt en start de container
pct create "${CTID}" "${TEMPLATE}" \
    --hostname "${HOSTNAME}" \
    --rootfs "${STORAGE}:${DISK_SIZE}" \
    --memory "${MEMORY}" \
    --cores "${CORES}" \
    --net0 "name=eth0,bridge=${BRIDGE},ip=${IPADDRESS}" \
    --unprivileged 1 \
    --features nesting=1 \
    --password "${ROOT_PASSWORD}" \
    --start 1

echo ""
echo "Container ${CTID} draait!"
echo ""
echo "  Console openen: pct enter ${CTID}"
