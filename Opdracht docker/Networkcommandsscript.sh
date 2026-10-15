#!/bin/bash
# ============================================================
# Docker Networking Commands Script
# Based on: "Introduction To Docker Networking: Advantages and Working"
# ============================================================

set -e  # Exit on error
# ------------------------------------------------------------
# CONFIGURATION VARIABLES
# Adjust these to match your environment
# ------------------------------------------------------------
CONTAINER_NAME="container"
CONTAINER_NAME_2="container2"
NETWORK_NAME="multi-host-network"
CONTAINER_IP="10.10.36.122"
NETWORK_ID="3695c422697f"   # Example network ID to remove along with NETWORK_NAME

# ------------------------------------------------------------
# HELPER FUNCTIONS
# ------------------------------------------------------------
print_header() {
    echo ""
    echo "============================================================"
    echo "  $1"
    echo "============================================================"
}

run_cmd() {
    echo ""
    echo "\$ $*"
    "$@"
}

# ------------------------------------------------------------
# 1. LIST NETWORKS ASSOCIATED WITH DOCKER
# ------------------------------------------------------------
print_header "1. List Docker Networks"
run_cmd docker network ls

# ------------------------------------------------------------
# 2. CONNECT A RUNNING CONTAINER TO A NETWORK
# ------------------------------------------------------------
print_header "2. Connect a Running Container to a Network"
run_cmd docker network connect "$NETWORK_NAME" "$CONTAINER_NAME"

# ------------------------------------------------------------
# 3. SPECIFY THE IP ADDRESS TO ASSIGN TO A CONTAINER
# ------------------------------------------------------------
print_header "3. Connect Container with a Specific IP Address"
run_cmd docker network connect --ip "$CONTAINER_IP" "$NETWORK_NAME" "$CONTAINER_NAME"

# ------------------------------------------------------------
# 4. CREATE NETWORK ALIASES FOR A CONTAINER
# ------------------------------------------------------------
print_header "4. Create Network Aliases for a Container"
run_cmd docker network connect --alias db --alias mysql "$NETWORK_NAME" "$CONTAINER_NAME_2"

# ------------------------------------------------------------
# 5. DISCONNECT A CONTAINER FROM A NETWORK
# ------------------------------------------------------------
print_header "5. Disconnect a Container from a Network"
run_cmd docker network disconnect "$NETWORK_NAME" "$CONTAINER_NAME"

# ------------------------------------------------------------
# 6. REMOVE A SINGLE NETWORK
# ------------------------------------------------------------
print_header "6. Remove a Network"
run_cmd docker network rm "$NETWORK_NAME"

# ------------------------------------------------------------
# 7. REMOVE MULTIPLE NETWORKS AT ONCE
# ------------------------------------------------------------
print_header "7. Remove Multiple Networks"
run_cmd docker network rm "$NETWORK_ID" "$NETWORK_NAME"

# ------------------------------------------------------------
# 8. REMOVE ALL UNUSED NETWORKS
# ------------------------------------------------------------
print_header "8. Remove All Unused Networks"
run_cmd docker network prune -f

print_header "Docker Networking Script Completed"