#!/bin/bash
set -euo pipefail

# Load environment variables
export $(grep -v '^#' .env | xargs)

if [ ! -f .ec2_instance_id ]; then
    echo "Error: .ec2_instance_id file not found. Instance may not be running."
    exit 1
fi

INSTANCE_ID=$(cat .ec2_instance_id)

# Get public IP for SSH commands
if [ -f .ec2_public_ip ]; then
    PUBLIC_IP=$(cat .ec2_public_ip)

    echo "Stopping ComfyUI service/process on instance..."
    # Try to stop systemd service first, then fall back to pkill
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=10 ubuntu@"$PUBLIC_IP" '/bin/bash -c "
        if sudo systemctl is-active --quiet comfyui.service 2>/dev/null; then
            echo \"Stopping ComfyUI systemd service...\"
            sudo systemctl stop comfyui.service
            echo \"ComfyUI service stopped\"
        else
            echo \"Stopping ComfyUI process...\"
            pkill -f \"main.py.*comfyui\" || pkill -f \"python3 main.py\" && echo \"ComfyUI process stopped\" || echo \"No ComfyUI process found\"
        fi
    "' 2>/dev/null || echo "Could not connect to instance to stop ComfyUI (instance may already be stopped)"
    echo ""
fi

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
