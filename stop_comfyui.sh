#!/bin/bash
set -euo pipefail

# Load environment variables
export $(grep -v '^#' .env | xargs)

# Get public IP
if [ ! -f .ec2_public_ip ]; then
    echo "Error: .ec2_public_ip file not found. Instance may not be running."
    exit 1
fi

PUBLIC_IP=$(cat .ec2_public_ip)

echo "Stopping ComfyUI on EC2 instance..."
echo "Instance IP: $PUBLIC_IP"
echo ""

# Stop ComfyUI
ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$PUBLIC_IP" '/bin/bash -c "export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin && pkill -f \"main.py.*comfyui\" || pkill -f \"python3 main.py\" && echo \"ComfyUI stopped successfully\" || echo \"ComfyUI was not running\""'