#!/bin/bash

# EC2 Setup Script for ComfyUI
# This script creates a g6.xlarge EC2 instance and sets it up to run ComfyUI
# Usage: ./setup_comfyui.sh [--keep-running]

set -euo pipefail

# Parse command line arguments
KEEP_RUNNING=false
FORCE_SETUP=false
for arg in "$@"; do
    case $arg in
        --keep-running)
            KEEP_RUNNING=true
            shift
            ;;
        --force-ec2-setup)
            FORCE_SETUP=true
            shift
            ;;
        --help|-h)
            echo "EC2 Setup Script for ComfyUI"
            echo ""
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --keep-running       Keep the instance running after setup (default: prompt to stop)"
            echo "  --force-ec2-setup    Force re-run of setup script (removes completion flag)"
            echo "  --help, -h           Show this help message"
            echo ""
            echo "This script creates and configures a g6.xlarge EC2 instance with:"
            echo "  - ComfyUI (Stable Diffusion GUI and backend)"
            echo "  - S3 model storage and syncing"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg"
            echo "Usage: $0 [--keep-running] [--force-ec2-setup] [--help]"
            exit 1
            ;;
    esac
done

# Load environment variables
if [ ! -f .env ]; then
    echo "Error: .env file not found. Please copy .env.example to .env and configure it."
    exit 1
fi

export $(grep -v '^#' .env | xargs)

# Validate required environment variables
required_vars=("EC2_KEY_NAME" "PRIVATE_KEY" "EC2_SECURITY_GROUP" "AWS_REGION")
for var in "${required_vars[@]}"; do
    if [ -z "${!var:-}" ]; then
        echo "Error: Required environment variable $var is not set in .env"
        exit 1
    fi
done

# Configuration
INSTANCE_TYPE="${EC2_INSTANCE_TYPE:-g6.xlarge}"
VOLUME_SIZE="${EC2_VOLUME_SIZE:-150}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] $1${NC}"
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING: $1${NC}"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR: $1${NC}"
}

# Get the latest Deep Learning AMI with PyTorch 2.8 and Ubuntu 24.04
log "Fetching latest Deep Learning AMI..."
AMI_ID=$(aws ssm get-parameter --region us-east-1 \
    --name /aws/service/deeplearning/ami/x86_64/oss-nvidia-driver-gpu-pytorch-2.8-ubuntu-24.04/latest/ami-id \
    --query "Parameter.Value" \
    --output text)

if [ -z "$AMI_ID" ] || [ "$AMI_ID" = "None" ]; then
    error "Failed to fetch AMI ID from AWS SSM"
    exit 1
fi

log "Using AMI: $AMI_ID (Deep Learning AMI - PyTorch 2.8 Ubuntu 24.04)"

# Copy AWS credentials to instance
copy_aws_credentials() {
    local public_ip="$1"

    # Check if AWS credentials exist locally
    if [ ! -f ~/.aws/credentials ]; then
        warn "AWS credentials not found at ~/.aws/credentials. S3 sync may fail."
        return 1
    fi

    log "Copying AWS credentials to instance..."

    # Create AWS directory on instance
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$public_ip" "mkdir -p ~/.aws"

    # Copy credentials and config
    scp -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ~/.aws/credentials ubuntu@"$public_ip":~/.aws/ 2>/dev/null || warn "Failed to copy credentials"

    if [ -f ~/.aws/config ]; then
        scp -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ~/.aws/config ubuntu@"$public_ip":~/.aws/ 2>/dev/null || warn "Failed to copy config"
    fi

    log "AWS credentials copied to instance"
    return 0
}

# Copy setup script to instance
copy_setup_script() {
    local public_ip="$1"

    # Check if setup_on_ec2.sh exists
    if [ ! -f "setup_on_ec2.sh" ]; then
        error "setup_on_ec2.sh file not found in current directory"
        exit 1
    fi

    log "Copying setup script to instance..."
    scp -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no setup_on_ec2.sh ubuntu@"$public_ip":/tmp/setup.sh

    # Make it executable
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$public_ip" "chmod +x /tmp/setup.sh"

    log "Setup script copied to /tmp/setup.sh on instance"
}
check_existing_instance() {
    if [ -f .ec2_instance_id ]; then
        local existing_instance_id=$(cat .ec2_instance_id)
        log "Found existing instance ID: $existing_instance_id"

        # Check instance state
        local state=$(aws ec2 describe-instances \
            --region "$AWS_REGION" \
            --instance-ids "$existing_instance_id" \
            --query 'Reservations[0].Instances[0].State.Name' \
            --output text 2>/dev/null || echo "not-found")

        case "$state" in
            "running")
                log "Existing instance is running. Getting public IP..."
                local public_ip=$(aws ec2 describe-instances \
                    --region "$AWS_REGION" \
                    --instance-ids "$existing_instance_id" \
                    --query 'Reservations[0].Instances[0].PublicIpAddress' \
                    --output text)
                echo "$public_ip" > .ec2_public_ip
                log "Using existing running instance: $existing_instance_id (IP: $public_ip)"
                return 0
                ;;
            "stopped")
                log "Found stopped instance. Starting it..."
                aws ec2 start-instances --region "$AWS_REGION" --instance-ids "$existing_instance_id"
                log "Waiting for instance to be running..."
                aws ec2 wait instance-running --region "$AWS_REGION" --instance-ids "$existing_instance_id"
                local public_ip=$(aws ec2 describe-instances \
                    --region "$AWS_REGION" \
                    --instance-ids "$existing_instance_id" \
                    --query 'Reservations[0].Instances[0].PublicIpAddress' \
                    --output text)
                echo "$public_ip" > .ec2_public_ip
                log "Started existing instance: $existing_instance_id (IP: $public_ip)"
                return 0
                ;;
            "stopping")
                log "Instance is stopping. Waiting for it to stop completely..."
                aws ec2 wait instance-stopped --region "$AWS_REGION" --instance-ids "$existing_instance_id"
                log "Instance stopped. Starting it..."
                aws ec2 start-instances --region "$AWS_REGION" --instance-ids "$existing_instance_id"
                log "Waiting for instance to be running..."
                aws ec2 wait instance-running --region "$AWS_REGION" --instance-ids "$existing_instance_id"
                local public_ip=$(aws ec2 describe-instances \
                    --region "$AWS_REGION" \
                    --instance-ids "$existing_instance_id" \
                    --query 'Reservations[0].Instances[0].PublicIpAddress' \
                    --output text)
                echo "$public_ip" > .ec2_public_ip
                log "Started existing instance: $existing_instance_id (IP: $public_ip)"
                return 0
                ;;
            "terminated"|"terminating"|"not-found")
                warn "Previous instance is terminated or not found. Will create new instance."
                rm -f .ec2_instance_id .ec2_public_ip
                return 1
                ;;
            *)
                warn "Instance is in state: $state. Will create new instance."
                return 1
                ;;
        esac
    fi
    return 1
}

# Launch EC2 instance
launch_instance() {
    log "Creating EC2 instance..."

    # Launch instance without user-data
    INSTANCE_ID=$(aws ec2 run-instances \
        --region "$AWS_REGION" \
        --image-id "$AMI_ID" \
        --instance-type "$INSTANCE_TYPE" \
        --key-name "$EC2_KEY_NAME" \
        --security-group-ids "$EC2_SECURITY_GROUP" \
        --block-device-mappings "[{\"DeviceName\":\"/dev/sda1\",\"Ebs\":{\"VolumeSize\":$VOLUME_SIZE,\"VolumeType\":\"gp3\"}}]" \
        --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=ComfyUI},{Key=Project,Value=ComfyUI-StableDiffusion}]" \
        --query 'Instances[0].InstanceId' \
        --output text)

    if [ "$INSTANCE_ID" = "None" ] || [ -z "$INSTANCE_ID" ]; then
        error "Failed to launch instance"
        exit 1
    fi

    log "Instance launched: $INSTANCE_ID"
    echo "$INSTANCE_ID" > .ec2_instance_id

    # Wait for instance to be running
    log "Waiting for instance to be running..."
    aws ec2 wait instance-running --region "$AWS_REGION" --instance-ids "$INSTANCE_ID"

    # Get public IP
    PUBLIC_IP=$(aws ec2 describe-instances \
        --region "$AWS_REGION" \
        --instance-ids "$INSTANCE_ID" \
        --query 'Reservations[0].Instances[0].PublicIpAddress' \
        --output text)

    log "Instance is running. Public IP: $PUBLIC_IP"
    echo "$PUBLIC_IP" > .ec2_public_ip

    return 0
}

# Wait for SSH to be available
wait_for_ssh() {
    local public_ip="$1"
    log "Waiting for SSH to be available..."

    local max_attempts=60
    local attempt=1

    while [ $attempt -le $max_attempts ]; do
        if ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 ubuntu@"$public_ip" echo "SSH ready" 2>/dev/null; then
            log "SSH is ready!"
            return 0
        fi
        echo -n "."
        sleep 5
        ((attempt++))
    done

    error "SSH connection timeout after $((max_attempts * 5)) seconds"
    return 1
}

# Run the setup script on the instance
run_setup_script() {
    local public_ip="$1"

    log "Running setup script on instance..."
    echo ""
    echo -e "${GREEN}=== Setup Progress ===${NC}"

    # Run the setup script with environment variables and stream output
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$public_ip" \
        "sudo S3_MODEL_BUCKET=$S3_MODEL_BUCKET AWS_REGION=$AWS_REGION /tmp/setup.sh" 2>&1 | while read line; do
            echo "[$(date +'%H:%M:%S')] $line"
            # Check for completion message
            if echo "$line" | grep -q "ComfyUI setup completed successfully"; then
                echo ""
                echo "=== 🎉 Setup Complete! ==="
            fi
        done

    echo ""
    log "Setup script execution completed. Verifying final status..."

    # Check completion status
    local status=$(ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$public_ip" \
        'if [ -f "/tmp/comfyui_setup_complete" ]; then echo "completed"; else echo "not-completed"; fi' 2>/dev/null || echo "unknown")

    if [ "$status" = "completed" ]; then
        log "✅ Setup verified as complete!"
        return 0
    else
        warn "⚠️  Could not verify completion flag. Setup may have failed."
        return 1
    fi
}

# Monitor setup progress (for background runs)
monitor_setup_progress() {
    local public_ip="$1"
    log "Monitoring setup progress..."
    echo ""
    echo -e "${YELLOW}Press Ctrl+C to exit monitoring (setup will continue in background)${NC}"
    echo -e "${GREEN}=== Setup Progress ===${NC}"

    # Monitor the setup log
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$public_ip" \
        'timeout 3600 tail -f /tmp/setup.log 2>/dev/null | while read line; do
            echo "[$(date +"%H:%M:%S")] $line"
            # Check for completion message
            if echo "$line" | grep -q "ComfyUI setup completed successfully"; then
                echo ""
                echo "=== 🎉 Setup Complete! ==="
                break
            fi
        done' || true

    echo ""
    log "Setup monitoring ended."
}

# Create stop instance function
create_stop_script() {
    cat > stop_instance.sh << 'EOF'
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
EOF
    chmod +x stop_instance.sh
    log "Created stop_instance.sh script"
}

# Create start instance function
create_start_script() {
    cat > start_instance.sh << 'EOF'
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
EOF
    chmod +x start_instance.sh
    log "Created start_instance.sh script"
}

# Main execution
main() {
    log "Starting EC2 setup for ComfyUI..."

    # Check if AWS CLI is configured
    if ! aws sts get-caller-identity &>/dev/null; then
        error "AWS CLI is not configured or credentials are invalid"
        exit 1
    fi

    # Check for existing instance first
    if check_existing_instance; then
        # Use existing instance
        INSTANCE_ID=$(cat .ec2_instance_id)
        PUBLIC_IP=$(cat .ec2_public_ip)
        log "Using existing instance: $INSTANCE_ID"
    else
        # Launch new instance
        launch_instance
        # Read instance details
        INSTANCE_ID=$(cat .ec2_instance_id)
        PUBLIC_IP=$(cat .ec2_public_ip)
    fi

    # Wait for SSH
    wait_for_ssh "$PUBLIC_IP"

    # Copy setup script to instance
    copy_setup_script "$PUBLIC_IP"

    # Copy AWS credentials for S3 access
    copy_aws_credentials "$PUBLIC_IP"

    # Copy AWS credentials to root for sudo access
    log "Copying AWS credentials to root user for sudo access..."
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$PUBLIC_IP" \
        "sudo mkdir -p /root/.aws && sudo cp ~/.aws/credentials /root/.aws/ 2>/dev/null && sudo cp ~/.aws/config /root/.aws/ 2>/dev/null || true"

    # Remove setup completion flag if --force-ec2-setup is specified
    if [ "$FORCE_SETUP" = true ]; then
        log "Removing setup completion flag (--force-ec2-setup specified)..."
        ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$PUBLIC_IP" \
            "sudo rm -f /tmp/comfyui_setup_complete && echo 'Setup completion flag removed'"
    fi

    # Create helper scripts
    create_stop_script
    create_start_script

    log "Instance ready and setup script copied!"
    echo ""
    echo "Instance Details:"
    echo "  Instance ID: $INSTANCE_ID"
    echo "  Public IP: $PUBLIC_IP"
    echo "  SSH: ssh -i $PRIVATE_KEY ubuntu@$PUBLIC_IP"
    echo ""
    echo "Setup script is available at: /tmp/setup.sh"
    echo ""

    # Ask user what they want to do
    echo "Choose how to proceed:"
    echo "  1. Run setup script now (with live progress monitoring)"
    echo "  2. Run setup script in background and monitor progress"
    echo "  3. Exit and run setup manually later"
    echo ""
    read -p "Enter choice (1/2/3): " -n 1 -r
    echo
    echo ""

    case $REPLY in
        1)
            log "Running setup script with live monitoring..."
            if run_setup_script "$PUBLIC_IP"; then
                log "🎉 Setup completed successfully!"
            else
                warn "Setup may have encountered issues. Check manually if needed."
            fi
            ;;
        2)
            log "Starting setup script in background..."
            ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@"$PUBLIC_IP" \
                "nohup sudo S3_MODEL_BUCKET=$S3_MODEL_BUCKET AWS_REGION=$AWS_REGION /tmp/setup.sh > /tmp/setup.log 2>&1 &"
            log "Setup script started in background"
            echo ""
            read -p "Monitor progress now? (y/n): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                monitor_setup_progress "$PUBLIC_IP"
            else
                echo "To monitor later, run:"
                echo "  ssh -i $PRIVATE_KEY ubuntu@$PUBLIC_IP 'tail -f /tmp/setup.log'"
            fi
            ;;
        3)
            log "Setup script ready for manual execution"
            echo ""
            echo "To run setup manually:"
            echo "  ssh -i $PRIVATE_KEY ubuntu@$PUBLIC_IP"
            echo "  sudo S3_MODEL_BUCKET=$S3_MODEL_BUCKET AWS_REGION=$AWS_REGION /tmp/setup.sh"
            echo ""
            echo "To monitor progress:"
            echo "  tail -f /tmp/setup.log"
            ;;
        *)
            warn "Invalid choice. Setup script is available at /tmp/setup.sh for manual execution."
            ;;
    esac

    echo ""
    echo "Management scripts created:"
    echo "  - ./start_instance.sh - Start stopped instance"
    echo "  - ./stop_instance.sh - Stop instance to save costs"
    echo ""

    if [ "$KEEP_RUNNING" = false ]; then
        warn "Remember to run ./stop_instance.sh when done to save costs!"
        echo ""
        read -p "Stop instance now to save costs? (y/n): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            log "Stopping instance to save costs..."
            ./stop_instance.sh
        fi
    else
        log "Instance will remain running as requested (--keep-running flag used)"
    fi
}

# Run main function
main "$@"