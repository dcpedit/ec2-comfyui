# EC2 ComfyUI Setup

Automated EC2 deployment script for running ComfyUI on AWS infrastructure with S3 model storage.

## Overview

This project provides a complete AWS EC2 setup for ComfyUI - a powerful and modular Stable Diffusion GUI and backend.

- **[ComfyUI](https://github.com/comfyanonymous/ComfyUI)**: Node-based interface for Stable Diffusion workflows with advanced features

## Features

- **g6.xlarge EC2 instance** with NVIDIA L4 GPU (24GB VRAM)
- **S3 integration** for persistent model storage and easy sharing
- **Automated dependency installation** (CUDA, PyTorch, flash-attention-2)
- **Web-based ComfyUI interface** accessible via browser
- **Cost optimization** with automatic instance stop/start scripts
- **Automatic AWS credential copying** for seamless S3 access

## Prerequisites

- AWS CLI configured with appropriate permissions (credentials at `~/.aws/credentials`)
- EC2 key pair created
- Security group with SSH access (port 22) and HTTP access (port 8188 for ComfyUI)
- S3 bucket for AI models (configurable via `S3_MODEL_BUCKET` in `.env`)

## Quick Start

### 1. Configuration

```bash
# Copy and configure environment variables
cp .env.example .env
# Edit .env with your AWS settings
```

Required `.env` variables:
```bash
EC2_KEY_NAME=your-keypair-name
PRIVATE_KEY=~/.ssh/your-keypair-name.pem
EC2_SECURITY_GROUP=sg-xxxxxxxxxxxxxxxxx
AWS_REGION=us-east-1
S3_MODEL_BUCKET=your-models-bucket-name
EC2_INSTANCE_TYPE=g6.xlarge
```

### 2. Deploy Instance

```bash
# Make script executable and run
chmod +x setup_comfyui.sh
./setup_comfyui.sh
```

**Installation Architecture:**
- `setup_comfyui.sh` - Main orchestration script
- `setup_on_ec2.sh` - EC2 installation script

Installation takes ~20-30 minutes and automatically syncs models from your S3 bucket.

### 3. Model Storage

Models are automatically synced from your S3 bucket during setup:

1. **Copies your AWS credentials** from `~/.aws/` to the EC2 instance
2. **Syncs models** from `S3_MODEL_BUCKET` to `/app/ComfyUI/models/`
3. **Re-sync models** anytime with:

```bash
ssh -i ~/.ssh/your-key.pem ubuntu@YOUR_IP
aws s3 sync s3://your-bucket-name/models /app/ComfyUI/models
```

**To populate your S3 bucket initially:**
```bash
# Download models locally then upload to S3
# Example: Stable Diffusion models
huggingface-cli download stabilityai/stable-diffusion-xl-base-1.0 --local-dir ./models/checkpoints/sdxl-base-1.0

# Upload to S3
aws s3 sync ./models s3://your-bucket-name/models
```

**ComfyUI Model Directory Structure:**
```
models/
├── checkpoints/          # Stable Diffusion checkpoints
├── vae/                  # VAE models
├── loras/                # LoRA models
├── embeddings/           # Textual inversion embeddings
├── controlnet/           # ControlNet models
├── clip/                 # CLIP models
└── upscale_models/       # Upscaler models
```

## Usage

### Accessing ComfyUI

After setup completes, ComfyUI will be accessible at:

```
http://YOUR_EC2_PUBLIC_IP:8188
```

The web interface provides a node-based workflow editor for creating complex image generation pipelines.

### Starting ComfyUI Manually

```bash
# SSH into instance
ssh -i ~/.ssh/your-key.pem ubuntu@YOUR_IP

# Start ComfyUI using the startup script
/app/start_comfyui.sh

# Or manually:
cd /app/ComfyUI
source venv/bin/activate
python main.py --listen 0.0.0.0 --port 8188
```

### ComfyUI API

ComfyUI also provides a REST API for programmatic access:

```bash
# Queue a workflow
curl -X POST http://YOUR_IP:8188/prompt -H "Content-Type: application/json" -d @workflow.json

# Check queue status
curl http://YOUR_IP:8188/queue

# Get system stats
curl http://YOUR_IP:8188/system_stats
```

## File Structure

```
/app/
├── ComfyUI/                      # ComfyUI repository
│   ├── venv/                     # Python virtual environment
│   ├── models/                   # S3-synced model storage
│   ├── input/                    # Input images
│   ├── output/                   # Generated outputs
│   └── custom_nodes/             # Custom node extensions
├── start_comfyui.sh              # Start ComfyUI server
└── verify_gpu.sh                 # GPU verification script
```

## Instance Management

### Stop Instance (Save Costs)
```bash
./stop_instance.sh
```

### Start Stopped Instance
```bash
./start_instance.sh
```

### Check Instance Status
```bash
aws ec2 describe-instances --region $AWS_REGION --instance-ids $(cat .ec2_instance_id)
```

## Environment Details

### ComfyUI Environment
- **Python**: Python 3 in virtual environment at `/app/ComfyUI/venv`
- **Installation**: Virtual environment (venv) for clean dependency management
- **Key dependencies**:
  - PyTorch 2.8.0 with CUDA 12.8
  - torchvision, torchaudio, torchsde
  - triton, sageattention (for optimized attention)
  - transformers, tokenizers, safetensors
  - aiohttp, pillow, scipy, numpy

## Cost Optimization

- **Instance Type**: g6.xlarge (~$1.00/hour when running)
- **S3 Storage**: Only pay for storage used (~$0.023/GB/month)
- **EBS Volume**: 150GB gp3 (~$12/month)
- **Auto-stop**: Use `./stop_instance.sh` when not in use
- **Model sharing**: S3 allows easy sharing of models across multiple instances

## Troubleshooting

### Common Issues

1. **CUDA/GPU not detected**:
   ```bash
   nvidia-smi
   cd /app/ComfyUI && source venv/bin/activate
   python -c "import torch; print(torch.cuda.is_available())"
   ```

2. **S3 sync failures**:
   - Check AWS credentials: `aws sts get-caller-identity`
   - Verify S3 access: `aws s3 ls s3://your-bucket-name/`
   - Re-sync models: `aws s3 sync s3://your-bucket-name/models /app/ComfyUI/models`

3. **Out of memory errors**:
   - Use smaller models or lower resolution settings
   - Enable model offloading in ComfyUI settings
   - Use `--lowvram` or `--novram` flags when starting ComfyUI

4. **Cannot access web interface**:
   - Check security group allows inbound traffic on port 8188
   - Verify ComfyUI is running: `ps aux | grep main.py`
   - Check firewall: `sudo ufw status`

### Logs and Debugging

```bash
# Installation logs
tail -f /var/log/cloud-init-output.log

# ComfyUI logs (when running via systemd)
sudo journalctl -u comfyui -f

# Check Python packages
cd /app/ComfyUI && source venv/bin/activate
pip list | grep torch
python -c "import torch; print(torch.__version__)"
```

## Security Notes

- AWS credentials are copied from local machine to EC2 instance
- Models stored in S3 persist across instance restarts
- SSH key required for instance access
- ComfyUI web interface is exposed on port 8188 - consider using VPN or IP restrictions for production
- Consider using IAM roles instead of credentials for production deployments

## Advanced Usage

### Installing Custom Nodes

```bash
cd /app/ComfyUI
source venv/bin/activate
cd custom_nodes
git clone https://github.com/username/custom-node-repo.git
cd custom-node-repo
pip install -r requirements.txt
```

### Using Different Models

ComfyUI supports various model formats:
- Stable Diffusion 1.5, 2.x, XL
- ControlNet
- LoRA
- Textual Inversion
- IP-Adapter
- AnimateDiff

Place models in the appropriate subdirectory under `/app/ComfyUI/models/`

## License

This setup script is provided as-is. ComfyUI maintains its own license (GPL-3.0).

## Contributing

For setup script issues, please open an issue. For ComfyUI-specific problems, refer to the [official repository](https://github.com/comfyanonymous/ComfyUI).