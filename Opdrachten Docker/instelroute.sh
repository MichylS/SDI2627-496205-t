
#!/bin/bash
set -euo pipefail

DOCKER_HOST_IP="10.24.20.71"

ip route replace 192.168.94.0/24 via "$DOCKER_HOST_IP"
ip route replace 192.168.95.0/24 via "$DOCKER_HOST_IP"

echo "Routes ingesteld:"
ip route get 192.168.94.10
ip route get 192.168.95.10
