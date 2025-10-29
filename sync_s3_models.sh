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

echo "Syncing models from S3 to EC2 instance..."
echo "Instance IP: $PUBLIC_IP"
echo "S3 Bucket: $S3_MODEL_BUCKET"
echo ""

# Sync models from S3
ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$PUBLIC_IP" "aws s3 sync s3://$S3_MODEL_BUCKET/comfyui/models /app/ComfyUI/models"

echo ""
echo "Model sync complete!"
