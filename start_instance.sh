#!/bin/bash
set -euo pipefail

# Load environment variables
export $(grep -v '^#' .env | xargs)

if [ ! -f .ec2_instance_id ]; then
    echo "Error: .ec2_instance_id file not found. Instance may not exist."
    exit 1
fi

INSTANCE_ID=$(cat .ec2_instance_id)

echo "Starting instance: $INSTANCE_ID"
aws ec2 start-instances --region "$AWS_REGION" --instance-ids "$INSTANCE_ID"

echo "Waiting for instance to be running..."
aws ec2 wait instance-running --region "$AWS_REGION" --instance-ids "$INSTANCE_ID"

# Get new public IP
PUBLIC_IP=$(aws ec2 describe-instances \
    --region "$AWS_REGION" \
    --instance-ids "$INSTANCE_ID" \
    --query 'Reservations[0].Instances[0].PublicIpAddress' \
    --output text)

# Check if IP has changed
if [ -f .ec2_public_ip ]; then
    OLD_IP=$(cat .ec2_public_ip)
    if [ "$PUBLIC_IP" != "$OLD_IP" ]; then
        echo "Public IP changed: $OLD_IP -> $PUBLIC_IP"
    fi
fi

echo "$PUBLIC_IP" > .ec2_public_ip

# Wait for SSH to be available
echo "Waiting for SSH to be available..."
max_attempts=30
attempt=1
while [ $attempt -le $max_attempts ]; do
    if ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 ubuntu@"$PUBLIC_IP" echo "SSH ready" 2>/dev/null; then
        echo "SSH is ready!"
        break
    fi
    echo -n "."
    sleep 5
    ((attempt++))
done

# Ensure AWS credentials are available for root
echo "Ensuring AWS credentials are available for root user..."
ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$PUBLIC_IP" \
    "sudo mkdir -p /root/.aws && sudo cp ~/.aws/credentials /root/.aws/ 2>/dev/null && sudo cp ~/.aws/config /root/.aws/ 2>/dev/null || echo 'Note: AWS credentials not found in ~/.aws/'" 2>/dev/null

echo "Instance started successfully!"
echo "Public IP: $PUBLIC_IP"
echo "SSH: ssh -i $PRIVATE_KEY ubuntu@$PUBLIC_IP"
