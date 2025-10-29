#!/bin/bash

# Load environment variables
source "$(dirname "$0")/.env"

# Get instance ID
INSTANCE_ID=$(cat "$(dirname "$0")/.ec2_instance_id")

# Colors for output
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Time range (default: last 5 minutes)
MINUTES=${1:-5}
START_TIME=$(date -u -v-${MINUTES}M +%Y-%m-%dT%H:%M:%S)
END_TIME=$(date -u +%Y-%m-%dT%H:%M:%S)

echo -e "${BLUE}=== EC2 ComfyUI Metrics (Last ${MINUTES} minutes) ===${NC}\n"

# GPU Utilization
echo -e "${GREEN}GPU Utilization:${NC}"
aws cloudwatch get-metric-statistics \
  --namespace ComfyUI/GPU \
  --metric-name GPUUtilization \
  --dimensions Name=InstanceId,Value=$INSTANCE_ID \
  --start-time $START_TIME \
  --end-time $END_TIME \
  --period 60 \
  --statistics Average Maximum \
  --region $AWS_REGION \
  --query 'Datapoints | sort_by(@, &Timestamp) | [-5:].{Time:Timestamp, Avg:Average, Max:Maximum}' \
  --output table

# GPU Memory Utilization
echo -e "\n${GREEN}GPU Memory Utilization:${NC}"
aws cloudwatch get-metric-statistics \
  --namespace ComfyUI/GPU \
  --metric-name GPUMemoryUtilization \
  --dimensions Name=InstanceId,Value=$INSTANCE_ID \
  --start-time $START_TIME \
  --end-time $END_TIME \
  --period 60 \
  --statistics Average Maximum \
  --region $AWS_REGION \
  --query 'Datapoints | sort_by(@, &Timestamp) | [-5:].{Time:Timestamp, Avg:Average, Max:Maximum}' \
  --output table

# GPU Memory Used (MB)
echo -e "\n${GREEN}GPU Memory Used (MB):${NC}"
aws cloudwatch get-metric-statistics \
  --namespace ComfyUI/GPU \
  --metric-name GPUMemoryUsed \
  --dimensions Name=InstanceId,Value=$INSTANCE_ID \
  --start-time $START_TIME \
  --end-time $END_TIME \
  --period 60 \
  --statistics Average Maximum \
  --region $AWS_REGION \
  --query 'Datapoints | sort_by(@, &Timestamp) | [-5:].{Time:Timestamp, Avg:Average, Max:Maximum}' \
  --output table

# GPU Temperature
echo -e "\n${GREEN}GPU Temperature (°C):${NC}"
aws cloudwatch get-metric-statistics \
  --namespace ComfyUI/GPU \
  --metric-name GPUTemperature \
  --dimensions Name=InstanceId,Value=$INSTANCE_ID \
  --start-time $START_TIME \
  --end-time $END_TIME \
  --period 60 \
  --statistics Average Maximum \
  --region $AWS_REGION \
  --query 'Datapoints | sort_by(@, &Timestamp) | [-5:].{Time:Timestamp, Avg:Average, Max:Maximum}' \
  --output table

# System Memory Utilization
echo -e "\n${GREEN}System Memory Utilization:${NC}"
aws cloudwatch get-metric-statistics \
  --namespace ComfyUI/EC2 \
  --metric-name MemoryUtilization \
  --start-time $START_TIME \
  --end-time $END_TIME \
  --period 60 \
  --statistics Average Maximum \
  --region $AWS_REGION \
  --query 'Datapoints | sort_by(@, &Timestamp) | [-5:].{Time:Timestamp, Avg:Average, Max:Maximum}' \
  --output table

# Disk Utilization
echo -e "\n${GREEN}Disk Utilization:${NC}"
aws cloudwatch get-metric-statistics \
  --namespace ComfyUI/EC2 \
  --metric-name DiskUtilization \
  --start-time $START_TIME \
  --end-time $END_TIME \
  --period 60 \
  --statistics Average Maximum \
  --region $AWS_REGION \
  --query 'Datapoints | sort_by(@, &Timestamp) | [-5:].{Time:Timestamp, Avg:Average, Max:Maximum}' \
  --output table

echo -e "\n${YELLOW}Instance: $INSTANCE_ID${NC}"
echo -e "${YELLOW}Region: $AWS_REGION${NC}"
echo -e "\n${BLUE}Usage: ./view_metrics.sh [minutes]${NC}"
echo -e "${BLUE}Example: ./view_metrics.sh 10  # View last 10 minutes${NC}"
