#!/bin/bash
set -euo pipefail

# Load environment variables
if [ -f .env ]; then
    export $(grep -v '^#' .env | xargs) 2>/dev/null || true
fi

# Get public IP
if [ ! -f .ec2_public_ip ]; then
    echo "Error: .ec2_public_ip file not found. Instance may not be running."
    exit 1
fi

PUBLIC_IP=$(cat .ec2_public_ip)

echo "Stopping ComfyUI on EC2 instance..."
echo "Instance IP: $PUBLIC_IP"
echo ""

# Function to stop ComfyUI with multiple fallback methods
stop_comfyui() {
    local ip="$1"
    local max_attempts=5
    local attempt=0

    while [ $attempt -lt $max_attempts ]; do
        attempt=$((attempt + 1))
        echo "Stop attempt $attempt/$max_attempts..."

        # Method 1: Try to stop via systemd service if it's running
        echo "  Attempting to stop via systemd service..."
        ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 ubuntu@"$ip" \
            "sudo systemctl is-active --quiet comfyui.service 2>/dev/null && sudo systemctl stop comfyui.service" 2>/dev/null && echo "  ✓ Stopped via systemd" && return 0

        sleep 1

        # Method 2: Kill by port 8188 (most reliable)
        echo "  Attempting to kill process on port 8188..."
        ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 ubuntu@"$ip" \
            "sudo lsof -i :8188 -t 2>/dev/null | xargs -r sudo kill -9 2>/dev/null || true" 2>/dev/null

        sleep 1

        # Method 3: Kill all Python processes running main.py
        echo "  Attempting to kill Python main.py processes..."
        ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 ubuntu@"$ip" \
            "sudo pkill -9 -f 'python.*main.py' 2>/dev/null || true" 2>/dev/null

        sleep 1

        # Method 4: Kill all Python processes in /app/ComfyUI
        echo "  Attempting to kill all ComfyUI processes..."
        ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 ubuntu@"$ip" \
            "sudo pkill -9 -f '/app/ComfyUI' 2>/dev/null || true" 2>/dev/null

        sleep 2

        # Check if process is gone
        if ! ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 ubuntu@"$ip" \
            "lsof -i :8188 >/dev/null 2>&1 || pgrep -f '/app/ComfyUI.*[m]ain.py' >/dev/null 2>&1" 2>/dev/null; then
            echo "  ✓ ComfyUI process confirmed stopped"
            return 0
        fi
    done

    return 1
}

# Verify ComfyUI is running
echo "Checking if ComfyUI is running..."
if ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 ubuntu@"$PUBLIC_IP" \
    "lsof -i :8188 >/dev/null 2>&1 || pgrep -f '/app/ComfyUI.*[m]ain.py' >/dev/null 2>&1" 2>/dev/null; then
    echo "✓ ComfyUI is running"
else
    echo "⚠️  ComfyUI is not running"
    exit 0
fi

# Attempt to stop
echo ""
if stop_comfyui "$PUBLIC_IP"; then
    echo ""
    echo "Verifying ComfyUI has stopped..."
    sleep 2

    # Final verification
    if ! ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 ubuntu@"$PUBLIC_IP" \
        "lsof -i :8188 >/dev/null 2>&1 || pgrep -f '/app/ComfyUI.*[m]ain.py' >/dev/null 2>&1" 2>/dev/null; then
        echo "✅ ComfyUI stopped successfully"
        exit 0
    else
        echo "⚠️  ComfyUI still running after stop attempts"
        # List running processes for debugging
        echo ""
        echo "Running processes on instance:"
        ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 ubuntu@"$PUBLIC_IP" \
            "ps aux | grep -E 'python|ComfyUI|main.py' | grep -v grep" 2>/dev/null || true
        exit 1
    fi
else
    echo "❌ Failed to stop ComfyUI"
    exit 1
fi
