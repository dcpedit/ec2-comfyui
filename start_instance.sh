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

echo "$PUBLIC_IP" > .ec2_public_ip
echo "Instance started successfully!"
echo "Public IP: $PUBLIC_IP"
echo "SSH: ssh -i $PRIVATE_KEY ubuntu@$PUBLIC_IP"
