#!/bin/bash

# Setup auto-stop CloudWatch alarm for idle EC2 ComfyUI instance
# Stops instance when BOTH CPU and GPU utilization are below threshold for specified duration

set -e

# Load environment variables
SCRIPT_DIR="$(dirname "$0")"
source "$SCRIPT_DIR/.env"

# Get instance ID
INSTANCE_ID=$(cat "$SCRIPT_DIR/.ec2_instance_id")

# Configuration
CPU_THRESHOLD=${CPU_THRESHOLD:-5}  # Stop if CPU < 5%
GPU_THRESHOLD=${GPU_THRESHOLD:-5}  # Stop if GPU < 5%
IDLE_MINUTES=${IDLE_MINUTES:-30}   # For 30 minutes
CHECK_INTERVAL=300                 # 5-minute intervals

# Calculate evaluation periods (how many consecutive checks)
EVALUATION_PERIODS=$((IDLE_MINUTES * 60 / CHECK_INTERVAL))

echo "Setting up auto-stop alarm for instance $INSTANCE_ID..."
echo ""
echo "Configuration:"
echo "  CPU Threshold: < ${CPU_THRESHOLD}%"
echo "  GPU Threshold: < ${GPU_THRESHOLD}%"
echo "  Idle Duration: ${IDLE_MINUTES} minutes"
echo "  Check Interval: ${CHECK_INTERVAL} seconds ($(($CHECK_INTERVAL / 60)) minutes)"
echo "  Evaluation Periods: ${EVALUATION_PERIODS}"
echo ""

# Confirm with user
read -p "This will STOP the instance when BOTH CPU AND GPU are idle. Continue? (y/N): " confirm
if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
    echo "Cancelled."
    exit 0
fi

echo ""
echo "Creating CloudWatch alarms..."

# 1. Create CPU alarm (no action, just for composite alarm)
echo "  - Creating CPU alarm..."
aws cloudwatch put-metric-alarm \
  --region "$AWS_REGION" \
  --alarm-name "comfyui-cpu-idle-${INSTANCE_ID}" \
  --alarm-description "CPU idle check for auto-stop" \
  --namespace "AWS/EC2" \
  --metric-name "CPUUtilization" \
  --statistic Average \
  --period "$CHECK_INTERVAL" \
  --evaluation-periods "$EVALUATION_PERIODS" \
  --threshold "$CPU_THRESHOLD" \
  --comparison-operator LessThanThreshold \
  --dimensions "Name=InstanceId,Value=${INSTANCE_ID}" \
  --treat-missing-data notBreaching

# 2. Create GPU alarm (no action, just for composite alarm)
echo "  - Creating GPU alarm..."
aws cloudwatch put-metric-alarm \
  --region "$AWS_REGION" \
  --alarm-name "comfyui-gpu-idle-${INSTANCE_ID}" \
  --alarm-description "GPU idle check for auto-stop" \
  --namespace "ComfyUI/GPU" \
  --metric-name "GPUUtilization" \
  --statistic Average \
  --period "$CHECK_INTERVAL" \
  --evaluation-periods "$EVALUATION_PERIODS" \
  --threshold "$GPU_THRESHOLD" \
  --comparison-operator LessThanThreshold \
  --dimensions "Name=InstanceId,Value=${INSTANCE_ID}" \
  --treat-missing-data notBreaching

# 3. Create composite alarm that triggers when BOTH CPU AND GPU are idle
echo "  - Creating composite alarm with stop action..."
aws cloudwatch put-composite-alarm \
  --region "$AWS_REGION" \
  --alarm-name "comfyui-auto-stop-${INSTANCE_ID}" \
  --alarm-description "Auto-stop ComfyUI instance when both CPU and GPU are idle" \
  --alarm-rule "ALARM(comfyui-cpu-idle-${INSTANCE_ID}) AND ALARM(comfyui-gpu-idle-${INSTANCE_ID})" \
  --alarm-actions "arn:aws:automate:${AWS_REGION}:ec2:stop"

echo ""
echo "✅ Auto-stop alarm created successfully!"
echo ""
echo "The instance will automatically stop when:"
echo "  CPU < ${CPU_THRESHOLD}% AND GPU < ${GPU_THRESHOLD}% for ${IDLE_MINUTES} consecutive minutes"
echo ""
echo "View alarm status:"
echo "  aws cloudwatch describe-alarms --region $AWS_REGION --alarm-names comfyui-auto-stop-${INSTANCE_ID}"
echo ""
echo "To disable auto-stop:"
echo "  aws cloudwatch delete-alarms --region $AWS_REGION --alarm-names \\"
echo "    comfyui-auto-stop-${INSTANCE_ID} \\"
echo "    comfyui-cpu-idle-${INSTANCE_ID} \\"
echo "    comfyui-gpu-idle-${INSTANCE_ID}"
echo ""
