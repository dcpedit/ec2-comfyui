#!/bin/bash
set -euo pipefail

# Load environment variables
export $(grep -v '^#' .env | xargs)

if [ ! -f .ec2_instance_id ]; then
    echo "Error: .ec2_instance_id file not found. Instance may not be running."
    exit 1
fi

INSTANCE_ID=$(cat .ec2_instance_id)

echo "Stopping instance: $INSTANCE_ID"
echo "Running: aws ec2 stop-instances --region $AWS_REGION --instance-ids $INSTANCE_ID"
aws ec2 stop-instances --region "$AWS_REGION" --instance-ids "$INSTANCE_ID"

if [ $? -eq 0 ]; then
    echo "Stop command executed successfully"
else
    echo "ERROR: Stop command failed with exit code $?"
    exit 1
fi

echo "Waiting for instance to stop..."
aws ec2 wait instance-stopped --region "$AWS_REGION" --instance-ids "$INSTANCE_ID"

if [ $? -eq 0 ]; then
    echo "Instance stopped successfully!"
    echo "To start again, run: ./start_instance.sh or aws ec2 start-instances --region $AWS_REGION --instance-ids $INSTANCE_ID"
else
    echo "WARNING: Instance may not have stopped properly"
    exit 1
fi
