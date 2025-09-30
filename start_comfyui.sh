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

echo "Starting ComfyUI on EC2 instance..."
echo "Instance IP: $PUBLIC_IP"
echo "ComfyUI URL: http://$PUBLIC_IP:8188"
echo ""

# Start ComfyUI
ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$PUBLIC_IP" "/app/start_comfyui.sh"