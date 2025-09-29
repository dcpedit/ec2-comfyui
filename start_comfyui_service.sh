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

echo "Starting ComfyUI service on EC2 instance..."
echo "Instance IP: $PUBLIC_IP"
echo ""

# Start ComfyUI as a systemd service
ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$PUBLIC_IP" "sudo systemctl start comfyui.service"

echo "ComfyUI service started!"
echo ""
echo "Access ComfyUI at: http://$PUBLIC_IP:8188"
echo ""
echo "To check status:"
echo "  ssh -i $PRIVATE_KEY ubuntu@$PUBLIC_IP 'sudo systemctl status comfyui.service'"
echo ""
echo "To view logs:"
echo "  ssh -i $PRIVATE_KEY ubuntu@$PUBLIC_IP 'sudo journalctl -u comfyui -f'"