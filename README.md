# EC2 AI Setup: VibeVoice & InfiniteTalk

Automated EC2 deployment script for running VibeVoice (text-to-speech) and InfiniteTalk (audio-driven video generation) on AWS infrastructure with EFS model storage.

## Overview

This project provides a complete AWS EC2 setup for two AI applications:

- **[VibeVoice](https://github.com/vibevoice-community/VibeVoice)**: Long-form conversational text-to-speech model (up to 90 minutes, multi-speaker)
- **[InfiniteTalk](https://github.com/MeiGen-AI/InfiniteTalk)**: Audio-driven video generation for lip-sync and video dubbing

## Features

- ✅ **g6.xlarge EC2 instance** with NVIDIA L4 GPU (24GB VRAM)
- ✅ **EFS integration** for persistent model storage across instances
- ✅ **Automated dependency installation** (CUDA, PyTorch, conda environments)
- ✅ **Command-line focused** setup (no web interfaces)
- ✅ **Cost optimization** with automatic instance stop/start scripts
- ✅ **Separate conda environments** for each application

## Prerequisites

- AWS CLI configured with appropriate permissions
- EC2 key pair created
- Security group with SSH access (port 22)
- EFS filesystem created (default: `fs-0e6b42e73abe38225`)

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
```

### 2. Deploy Instance

```bash
# Make script executable and run
chmod +x setup_vibevoice_infinitetalk.sh
./setup_vibevoice_infinitetalk.sh
```

**Installation Architecture:**
- `setup_vibevoice_infinitetalk.sh` - Main orchestration script
- `user-data.sh` - EC2 installation script with idempotency protection

Installation takes ~20-30 minutes. The script includes real-time progress monitoring.

### 3. Download Models

SSH to your instance and download required models to EFS:

```bash
ssh -i ~/.ssh/your-key.pem ubuntu@YOUR_IP

# Download VibeVoice models
huggingface-cli download vibevoice/VibeVoice-1.5B --local-dir /app/models/VibeVoice-1.5B
huggingface-cli download vibevoice/VibeVoice-7B --local-dir /app/models/VibeVoice-7B

# Download InfiniteTalk models
huggingface-cli download Wan-AI/Wan2.1-I2V-14B-480P --local-dir /app/models/Wan2.1-I2V-14B-480P
huggingface-cli download TencentGameMate/chinese-wav2vec2-base --local-dir /app/models/chinese-wav2vec2-base
huggingface-cli download MeiGen-AI/InfiniteTalk --local-dir /app/models/InfiniteTalk
```

## Usage

### VibeVoice (Text-to-Speech)

```bash
# Activate environment
/app/activate_vibevoice.sh

# Single speaker example
python demo/inference_from_file.py \
    --model_path /app/models/VibeVoice-7B \
    --txt_path demo/text_examples/1p_abs.txt \
    --speaker_names Alice

# Multi-speaker example
python demo/inference_from_file.py \
    --model_path /app/models/VibeVoice-7B \
    --txt_path demo/text_examples/2p_music.txt \
    --speaker_names Alice Frank
```

### InfiniteTalk (Video Generation)

```bash
# Activate environment
/app/activate_infinitetalk.sh

# Image-to-video generation
python generate_infinitetalk.py \
    --ckpt_dir /app/models/Wan2.1-I2V-14B-480P \
    --wav2vec_dir /app/models/chinese-wav2vec2-base \
    --infinitetalk_dir /app/models/InfiniteTalk/single/infinitetalk.safetensors \
    --input_json examples/single_example_image.json \
    --size infinitetalk-480 \
    --sample_steps 40 \
    --mode streaming \
    --motion_frame 9 \
    --save_file output_video
```

## File Structure

```
/app/
├── VibeVoice/                    # VibeVoice repository
├── InfiniteTalk/                 # InfiniteTalk repository
├── models/                       # EFS-mounted model storage
├── activate_vibevoice.sh         # Activate VibeVoice environment
├── activate_infinitetalk.sh      # Activate InfiniteTalk environment
├── vibevoice_example.sh          # VibeVoice CLI examples
└── infinitetalk_example.sh       # InfiniteTalk CLI examples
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
aws ec2 describe-instances --region $AWS_REGION --instance-ids $(cat .instance_id)
```

## Environment Details

### VibeVoice Environment
- **Conda environment**: `vibevoice`
- **Python**: 3.10
- **Key dependencies**: torch, transformers, diffusers, librosa
- **Models**: 1.5B (faster) and 7B (better quality) variants

### InfiniteTalk Environment
- **Conda environment**: `infinitetalk`
- **Python**: 3.10
- **Key dependencies**: torch, xformers, flash-attention, opencv
- **Models**: Wan2.1-I2V-14B base model + audio conditioning weights

## Cost Optimization

- **Instance Type**: g6.xlarge (~$1.00/hour when running)
- **EFS Storage**: Only pay for storage used (~$0.30/GB/month)
- **EBS Volume**: 150GB gp3 (~$12/month)
- **Auto-stop**: Use `./stop_instance.sh` when not in use

## Troubleshooting

### Common Issues

1. **CUDA/GPU not detected**:
   ```bash
   nvidia-smi  # Should show L4 GPU
   python -c "import torch; print(torch.cuda.is_available())"
   ```

2. **Model download failures**:
   - Check EFS mount: `df -h | grep /app/models`
   - Verify huggingface-cli: `huggingface-cli --help`

3. **Out of memory errors**:
   - Use smaller models (VibeVoice-1.5B instead of 7B)
   - Add InfiniteTalk memory optimization flags

### Logs and Debugging

```bash
# Installation logs
tail -f /var/log/cloud-init-output.log

# Environment activation
source /opt/miniconda3/bin/activate vibevoice
# or
source /opt/miniconda3/bin/activate infinitetalk
```

## Security Notes

- EFS filesystem mounted with default security group settings
- Instance stops automatically but EFS data persists
- Models stored in EFS are accessible across instance restarts
- SSH key required for instance access

## License

This setup script is provided as-is. Individual applications maintain their respective licenses:
- VibeVoice: MIT License
- InfiniteTalk: Apache 2.0 License

## Contributing

For issues with the setup script, please open an issue. For application-specific problems, refer to the original repositories.