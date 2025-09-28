#!/bin/bash
set -euo pipefail

# Define EFS ID and AWS Region - should be set via environment variable or default
EFS_ID="${EFS_ID:-fs-0e6b42e73abe38225}"
AWS_REGION="${AWS_REGION:-us-east-1}"

# Check if setup already completed
SETUP_COMPLETE_FLAG="/tmp/ec2_ai_setup_complete"
if [ -f "$SETUP_COMPLETE_FLAG" ]; then
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] Setup already completed, exiting..."
    exit 0
fi

echo "[$(date +'%Y-%m-%d %H:%M:%S')] Starting EC2 AI environment setup..."
echo "[$(date +'%Y-%m-%d %H:%M:%S')] Using EFS ID: $EFS_ID"

# Update system
apt-get update && apt-get upgrade -y

# Install basic dependencies
apt-get install -y \
    curl \
    wget \
    git \
    build-essential \
    python3 \
    python3-dev \
    python3-venv \
    python3-pip \
    nvidia-driver-535 \
    nvidia-utils-535 \
    ffmpeg \
    libsndfile1 \
    libgl1-mesa-dev \
    libegl1-mesa-dev \
    libxrandr2 \
    libxss1 \
    libxcursor1 \
    libxcomposite1 \
    libasound2t64 \
    libxi6 \
    libxtst6 \
    cmake \
    pkg-config \
    libnss3-dev \
    libatk-bridge2.0-dev \
    libdrm2 \
    libxcomposite-dev \
    libxdamage1 \
    libgbm1 \
    unzip \
    libffi-dev \
    libssl-dev \
    libjpeg-dev \
    libpng-dev \
    zlib1g-dev \
    libavcodec-dev \
    libavformat-dev \
    libavutil-dev \
    libswscale-dev \
    libswresample-dev \
    libgstreamer1.0-dev \
    libgstreamer-plugins-base1.0-dev

# Install conda/miniconda
cd /tmp
wget https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-x86_64.sh
bash Miniconda3-latest-Linux-x86_64.sh -b -p /opt/miniconda3
ln -s /opt/miniconda3/bin/conda /usr/local/bin/conda
ln -s /opt/miniconda3/bin/python /usr/local/bin/python

# Initialize conda for bash
/opt/miniconda3/bin/conda init bash

# Fix PS1 issue and source bashrc
export PS1='$ '
source ~/.bashrc 2>/dev/null || source /opt/miniconda3/bin/activate

# Install nvidia-container-toolkit for Docker (if needed later)
distribution=$(. /etc/os-release;echo $ID$VERSION_ID)
curl -s -L https://nvidia.github.io/nvidia-docker/gpgkey | apt-key add -
curl -s -L https://nvidia.github.io/nvidia-docker/$distribution/nvidia-docker.list | tee /etc/apt/sources.list.d/nvidia-docker.list
apt-get update && apt-get install -y nvidia-container-toolkit

# Create app directory
mkdir -p /app
cd /app

# Define log function for user data script
log() {
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] $1"
}

# Clone repositories
log "Cloning VibeVoice repository..."
if ! git clone https://github.com/vibevoice-community/VibeVoice.git; then
    log "ERROR: Failed to clone VibeVoice repository"
    exit 1
fi

log "Cloning InfiniteTalk repository..."
if ! git clone https://github.com/MeiGen-AI/InfiniteTalk.git; then
    log "ERROR: Failed to clone InfiniteTalk repository"
    exit 1
fi

# Create conda environment for VibeVoice
log "Setting up VibeVoice environment..."
/opt/miniconda3/bin/conda create -n vibevoice python=3.10 -y

# Activate VibeVoice environment
export PATH="/opt/miniconda3/bin:$PATH"
source /opt/miniconda3/bin/activate vibevoice

# Install VibeVoice dependencies
cd /app/VibeVoice
log "Installing PyTorch for VibeVoice..."
pip install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu121

log "Installing VibeVoice package..."
pip install -e .

# Verify VibeVoice installation
log "Verifying VibeVoice installation..."
python -c "import vibevoice; print('VibeVoice installed successfully')" || log "WARNING: VibeVoice import failed"

# Create conda environment for InfiniteTalk
log "Setting up InfiniteTalk environment..."
/opt/miniconda3/bin/conda create -n infinitetalk python=3.10 -y

# Activate InfiniteTalk environment
export PATH="/opt/miniconda3/bin:$PATH"
source /opt/miniconda3/bin/activate infinitetalk

# Install InfiniteTalk dependencies
cd /app/InfiniteTalk
log "Installing PyTorch for InfiniteTalk..."
pip install torch==2.4.1 torchvision==0.19.1 torchaudio==2.4.1 --index-url https://download.pytorch.org/whl/cu121

log "Installing xformers for InfiniteTalk..."
pip install -U xformers==0.0.28 --index-url https://download.pytorch.org/whl/cu121

# Install core InfiniteTalk dependencies (skip flash-attn due to compilation issues)
log "Installing core InfiniteTalk dependencies..."
pip install diffusers>=0.31.0 transformers>=4.49.0 accelerate>=1.1.1 tqdm imageio easydict ftfy
pip install imageio-ffmpeg scikit-image loguru gradio>=5.0.0 huggingface_hub
pip install einops opencv-python xfuser soundfile optimum-quanto==0.2.6 librosa decord

# Install additional system dependencies with conda
log "Installing conda dependencies..."
/opt/miniconda3/bin/conda install -c conda-forge ffmpeg -y

# Verify InfiniteTalk installation
log "Verifying InfiniteTalk installation..."
python -c "import torch; print(f'CUDA available: {torch.cuda.is_available()}'); print(f'GPU count: {torch.cuda.device_count()}')" || log "WARNING: CUDA verification failed"
log "Testing InfiniteTalk import..."
python -c "import wan; print('✅ InfiniteTalk imports successfully!')" || log "WARNING: InfiniteTalk import failed"

# Install EFS utils first
log "Installing NFS utilities for EFS..."
apt-get install -y nfs-common

# Create directory for models and mount EFS
log "Setting up EFS mount at /app/models..."
mkdir -p /app/models

# Add EFS mount to fstab with proper options (for persistent mounting)
echo "$EFS_ID.efs.$AWS_REGION.amazonaws.com:/ /app/models nfs4 nfsvers=4.1,rsize=1048576,wsize=1048576,hard,intr 0 0" >> /etc/fstab

# Mount EFS with retry logic
log "Mounting EFS filesystem..."
for i in {1..3}; do
    if mount -t nfs4 -o nfsvers=4.1,rsize=1048576,wsize=1048576,hard,intr $EFS_ID.efs.$AWS_REGION.amazonaws.com:/ /app/models; then
        log "EFS mounted successfully on attempt $i"
        break
    else
        log "EFS mount attempt $i failed, retrying..."
        sleep 10
    fi
    if [ $i -eq 3 ]; then
        log "ERROR: EFS mount failed after 3 attempts"
        exit 1
    fi
done

# Verify EFS mount
if mountpoint -q /app/models; then
    log "EFS mounted successfully at /app/models"
    df -h /app/models
else
    log "ERROR: EFS mount verification failed"
    exit 1
fi

# Create example command scripts for CLI usage
cat > /app/vibevoice_example.sh << 'VIBESCRIPT'
#!/bin/bash
# Example VibeVoice CLI usage
cd /app/VibeVoice
source /opt/miniconda3/bin/activate vibevoice

# Example 1: Single speaker
python demo/inference_from_file.py \
    --model_path /app/models/VibeVoice-7B \
    --txt_path demo/text_examples/1p_abs.txt \
    --speaker_names Alice

# Example 2: Multiple speakers
python demo/inference_from_file.py \
    --model_path /app/models/VibeVoice-7B \
    --txt_path demo/text_examples/2p_music.txt \
    --speaker_names Alice Frank
VIBESCRIPT

cat > /app/infinitetalk_example.sh << 'INFINITESCRIPT'
#!/bin/bash
# Example InfiniteTalk CLI usage
cd /app/InfiniteTalk
source /opt/miniconda3/bin/activate infinitetalk

# Example: Image to video generation
python generate_infinitetalk.py \
    --ckpt_dir /app/models/Wan2.1-I2V-14B-480P \
    --wav2vec_dir /app/models/chinese-wav2vec2-base \
    --infinitetalk_dir /app/models/InfiniteTalk/single/infinitetalk.safetensors \
    --input_json examples/single_example_image.json \
    --size infinitetalk-480 \
    --sample_steps 40 \
    --mode streaming \
    --motion_frame 9 \
    --save_file infinitetalk_output
INFINITESCRIPT

chmod +x /app/vibevoice_example.sh
chmod +x /app/infinitetalk_example.sh

# Download initial models using cached payload
log "Setting up model directories and initial downloads..."
cd /app/InfiniteTalk

# Create weights directory structure
mkdir -p weights/{Wan2.1-I2V-14B-480P,chinese-wav2vec2-base,InfiniteTalk}

# Use huggingface-cli to download models to EFS mounted directory
pip install huggingface_hub

# Download AI models to EFS storage automatically
log "Downloading AI models to EFS storage..."
log "This may take 15-30 minutes depending on network speed..."

# Download VibeVoice models
log "Downloading VibeVoice models..."
huggingface-cli download vibevoice/VibeVoice-7B --local-dir /app/models/VibeVoice-7B

# Download InfiniteTalk models
log "Downloading InfiniteTalk models..."
huggingface-cli download Wan-AI/Wan2.1-I2V-14B-480P --local-dir /app/models/Wan2.1-I2V-14B-480P
huggingface-cli download TencentGameMate/chinese-wav2vec2-base --local-dir /app/models/chinese-wav2vec2-base
huggingface-cli download MeiGen-AI/InfiniteTalk --local-dir /app/models/InfiniteTalk

log "Model downloads completed successfully!"

# Create environment activation helper scripts
cat > /app/activate_vibevoice.sh << 'ACTIVATEVIBE'
#!/bin/bash
echo "Activating VibeVoice environment..."
cd /app/VibeVoice
source /opt/miniconda3/bin/activate vibevoice
echo "Environment activated. You can now run VibeVoice commands."
echo "Example: python demo/inference_from_file.py --model_path /app/models/VibeVoice-7B --txt_path demo/text_examples/1p_abs.txt --speaker_names Alice"
bash
ACTIVATEVIBE

cat > /app/activate_infinitetalk.sh << 'ACTIVATEINFINITE'
#!/bin/bash
echo "Activating InfiniteTalk environment..."
cd /app/InfiniteTalk
source /opt/miniconda3/bin/activate infinitetalk
echo "Environment activated. You can now run InfiniteTalk commands."
echo "Example: python generate_infinitetalk.py --ckpt_dir /app/models/Wan2.1-I2V-14B-480P --wav2vec_dir /app/models/chinese-wav2vec2-base --infinitetalk_dir /app/models/InfiniteTalk/single/infinitetalk.safetensors --input_json examples/single_example_image.json"
bash
ACTIVATEINFINITE

chmod +x /app/activate_vibevoice.sh
chmod +x /app/activate_infinitetalk.sh

# Set ownership
chown -R ubuntu:ubuntu /app

# Mark setup as complete
touch "$SETUP_COMPLETE_FLAG"

log "Setup complete! Available environments:"
echo "- VibeVoice: /app/activate_vibevoice.sh"
echo "- InfiniteTalk: /app/activate_infinitetalk.sh"
echo "- Example scripts: /app/vibevoice_example.sh, /app/infinitetalk_example.sh"

echo "[$(date +'%Y-%m-%d %H:%M:%S')] EC2 AI environment setup completed successfully!"
