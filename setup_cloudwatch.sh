#!/bin/bash

# Setup CloudWatch monitoring for EC2 ComfyUI instance
# This script installs and configures CloudWatch agent for RAM, disk, and GPU metrics

set -e

# Load environment variables
SCRIPT_DIR="$(dirname "$0")"
source "$SCRIPT_DIR/.env"

# Get instance IP
INSTANCE_ID=$(cat "$SCRIPT_DIR/.ec2_instance_id")
INSTANCE_IP=$(aws ec2 describe-instances --region $AWS_REGION --instance-ids $INSTANCE_ID --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)

echo "Setting up CloudWatch monitoring on instance $INSTANCE_ID ($INSTANCE_IP)..."

# 1. Install CloudWatch agent
echo "Step 1/5: Installing CloudWatch agent..."
ssh -i $PRIVATE_KEY -o StrictHostKeyChecking=no ubuntu@$INSTANCE_IP << 'EOF'
wget -q https://s3.amazonaws.com/amazoncloudwatch-agent/ubuntu/amd64/latest/amazon-cloudwatch-agent.deb
sudo dpkg -i -E ./amazon-cloudwatch-agent.deb
rm amazon-cloudwatch-agent.deb
echo "CloudWatch agent installed"
EOF

# 2. Create CloudWatch agent configuration
echo "Step 2/5: Creating CloudWatch agent configuration..."
ssh -i $PRIVATE_KEY -o StrictHostKeyChecking=no ubuntu@$INSTANCE_IP << 'EOF'
sudo tee /opt/aws/amazon-cloudwatch-agent/etc/cloudwatch-config.json > /dev/null << 'CONFIGEOF'
{
  "agent": {
    "metrics_collection_interval": 60,
    "run_as_user": "root"
  },
  "metrics": {
    "namespace": "ComfyUI/EC2",
    "metrics_collected": {
      "mem": {
        "measurement": [
          {
            "name": "mem_used_percent",
            "rename": "MemoryUtilization",
            "unit": "Percent"
          },
          {
            "name": "mem_used",
            "rename": "MemoryUsed",
            "unit": "Megabytes"
          },
          {
            "name": "mem_available",
            "rename": "MemoryAvailable",
            "unit": "Megabytes"
          }
        ],
        "metrics_collection_interval": 60
      },
      "disk": {
        "measurement": [
          {
            "name": "used_percent",
            "rename": "DiskUtilization",
            "unit": "Percent"
          }
        ],
        "metrics_collection_interval": 60,
        "resources": [
          "/"
        ]
      }
    }
  }
}
CONFIGEOF
echo "CloudWatch config created"
EOF

# 3. Create GPU metrics collection script
echo "Step 3/5: Creating GPU metrics collection script..."
ssh -i $PRIVATE_KEY -o StrictHostKeyChecking=no ubuntu@$INSTANCE_IP << 'EOF'
sudo tee /usr/local/bin/gpu_metrics.sh > /dev/null << 'SCRIPTEOF'
#!/bin/bash

# Get instance metadata using IMDSv2
TOKEN=$(curl -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" -s)
INSTANCE_ID=$(curl -H "X-aws-ec2-metadata-token: $TOKEN" -s http://169.254.169.254/latest/meta-data/instance-id)
REGION=$(curl -H "X-aws-ec2-metadata-token: $TOKEN" -s http://169.254.169.254/latest/meta-data/placement/region)

# Get GPU metrics from nvidia-smi
GPU_UTIL=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits)
GPU_MEM_USED=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits)
GPU_MEM_TOTAL=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits)
GPU_TEMP=$(nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader,nounits)

# Calculate GPU memory utilization percentage
GPU_MEM_UTIL=$(echo "scale=2; ($GPU_MEM_USED / $GPU_MEM_TOTAL) * 100" | bc)

# Send metrics to CloudWatch
aws cloudwatch put-metric-data --region $REGION --namespace ComfyUI/GPU \
  --metric-name GPUUtilization --value $GPU_UTIL --unit Percent \
  --dimensions InstanceId=$INSTANCE_ID

aws cloudwatch put-metric-data --region $REGION --namespace ComfyUI/GPU \
  --metric-name GPUMemoryUsed --value $GPU_MEM_USED --unit Megabytes \
  --dimensions InstanceId=$INSTANCE_ID

aws cloudwatch put-metric-data --region $REGION --namespace ComfyUI/GPU \
  --metric-name GPUMemoryUtilization --value $GPU_MEM_UTIL --unit Percent \
  --dimensions InstanceId=$INSTANCE_ID

aws cloudwatch put-metric-data --region $REGION --namespace ComfyUI/GPU \
  --metric-name GPUTemperature --value $GPU_TEMP --unit None \
  --dimensions InstanceId=$INSTANCE_ID
SCRIPTEOF

sudo chmod +x /usr/local/bin/gpu_metrics.sh
echo "GPU metrics script created"
EOF

# 4. Setup cron job for GPU metrics
echo "Step 4/5: Setting up cron job for GPU metrics..."
ssh -i $PRIVATE_KEY -o StrictHostKeyChecking=no ubuntu@$INSTANCE_IP << 'EOF'
(crontab -l 2>/dev/null | grep -v gpu_metrics.sh; echo "* * * * * /usr/local/bin/gpu_metrics.sh >> /var/log/gpu_metrics.log 2>&1") | crontab -
echo "Cron job configured"
EOF

# 5. Start CloudWatch agent
echo "Step 5/5: Starting CloudWatch agent..."
ssh -i $PRIVATE_KEY -o StrictHostKeyChecking=no ubuntu@$INSTANCE_IP << 'EOF'
sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 -s \
  -c file:/opt/aws/amazon-cloudwatch-agent/etc/cloudwatch-config.json
echo "CloudWatch agent started"
EOF

# Test GPU metrics script
echo "Testing GPU metrics collection..."
ssh -i $PRIVATE_KEY -o StrictHostKeyChecking=no ubuntu@$INSTANCE_IP 'sudo /usr/local/bin/gpu_metrics.sh'

echo ""
echo "✅ CloudWatch setup complete!"
echo ""
echo "Metrics will be available in 2-3 minutes at:"
echo "  - Namespace: ComfyUI/GPU (GPU metrics)"
echo "  - Namespace: ComfyUI/EC2 (RAM/Disk metrics)"
echo ""
echo "View metrics with: ./view_metrics.sh"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
read -p "Would you like to setup auto-stop when GPU is idle? (y/N): " setup_autostop
if [[ "$setup_autostop" =~ ^[Yy]$ ]]; then
    echo ""
    ./setup_auto_stop.sh
fi
