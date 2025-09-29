#!/bin/bash
set -euo pipefail

# Define S3 bucket and AWS Region - should be set via environment variable or default
S3_MODEL_BUCKET="${S3_MODEL_BUCKET:-comfyui-models-archive-1758833402}"
AWS_REGION="${AWS_REGION:-us-east-1}"

# Check if setup already completed
SETUP_COMPLETE_FLAG="/tmp/ec2_ai_setup_complete"
if [ -f "$SETUP_COMPLETE_FLAG" ]; then
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] Setup already completed, exiting..."
    exit 0
fi

echo "[$(date +'%Y-%m-%d %H:%M:%S')] Starting EC2 AI environment setup..."
echo "[$(date +'%Y-%m-%d %H:%M:%S')] Using S3 bucket: $S3_MODEL_BUCKET"

# Update system
apt-get update && apt-get upgrade -y

# Install basic dependencies - fixed for Ubuntu 24.04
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
    nvidia-dkms-535 \
    nvidia-cuda-toolkit \
    ffmpeg \
    libsndfile1 \
    libgl1-mesa-dev \
    libegl1-mesa-dev \
    libxrandr2 \
    libxss1 \
    libxcursor1 \
    libxcomposite1 \
    libasound2-dev \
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
    libgstreamer-plugins-base1.0-dev \
    espeak \
    espeak-data \
    libespeak-dev

# Install conda/miniconda (skip if already exists)
if [ ! -d "/opt/miniconda3" ]; then
    cd /tmp
    wget https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-x86_64.sh
    bash Miniconda3-latest-Linux-x86_64.sh -b -p /opt/miniconda3
    ln -s /opt/miniconda3/bin/conda /usr/local/bin/conda
    ln -s /opt/miniconda3/bin/python /usr/local/bin/python
else
    log "Miniconda already installed, skipping..."
fi

# Initialize conda for bash
/opt/miniconda3/bin/conda init bash

# Accept conda terms of service (required for non-interactive use)
source /opt/miniconda3/bin/activate
conda tos accept --override-channels --channel https://repo.anaconda.com/pkgs/main 2>/dev/null || true
conda tos accept --override-channels --channel https://repo.anaconda.com/pkgs/r 2>/dev/null || true

# Fix PS1 issue and source bashrc
export PS1='$ '
source ~/.bashrc 2>/dev/null || source /opt/miniconda3/bin/activate

# Install AWS CLI v2 (skip if already exists)
if ! command -v aws &> /dev/null; then
    cd /tmp
    curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
    unzip awscliv2.zip
    ./aws/install
    rm -rf aws awscliv2.zip
else
    log "AWS CLI already installed, skipping..."
fi

# Install nvidia-container-toolkit for Docker (if needed later)
distribution=$(. /etc/os-release;echo $ID$VERSION_ID)
curl -s -L https://nvidia.github.io/nvidia-docker/gpgkey | apt-key add -
curl -s -L https://nvidia.github.io/nvidia-docker/$distribution/nvidia-docker.list | tee /etc/apt/sources.list.d/nvidia-docker.list
apt-get update && apt-get install -y nvidia-container-toolkit

# Create app directory with proper permissions
mkdir -p /app
chown -R ubuntu:ubuntu /app
cd /app

# Define log function for user data script
log() {
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] $1"
}

# Clone repositories (skip if they already exist)
log "Cloning VibeVoice repository..."
if [ ! -d "VibeVoice" ]; then
    if ! git clone https://github.com/vibevoice-community/VibeVoice.git; then
        log "ERROR: Failed to clone VibeVoice repository"
        exit 1
    fi
else
    log "VibeVoice repository already exists, skipping..."
fi

log "Cloning InfiniteTalk repository..."
if [ ! -d "InfiniteTalk" ]; then
    if ! git clone https://github.com/MeiGen-AI/InfiniteTalk.git; then
        log "ERROR: Failed to clone InfiniteTalk repository"
        exit 1
    fi
else
    log "InfiniteTalk repository already exists, skipping..."
fi

# Create conda environment for VibeVoice (skip if exists)
log "Setting up VibeVoice environment..."
if ! /opt/miniconda3/bin/conda env list | grep -q "vibevoice"; then
    /opt/miniconda3/bin/conda create -n vibevoice python=3.10 -y
else
    log "VibeVoice environment already exists, skipping creation..."
fi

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

# Create conda environment for InfiniteTalk (skip if exists)
log "Setting up InfiniteTalk environment..."
if ! /opt/miniconda3/bin/conda env list | grep -q "infinitetalk"; then
    /opt/miniconda3/bin/conda create -n infinitetalk python=3.10 -y
else
    log "InfiniteTalk environment already exists, skipping creation..."
fi

# Activate InfiniteTalk environment
export PATH="/opt/miniconda3/bin:$PATH"
source /opt/miniconda3/bin/activate infinitetalk

# Install InfiniteTalk dependencies
cd /app/InfiniteTalk
log "Installing PyTorch for InfiniteTalk with compatible versions..."
pip install torch==2.4.1 torchvision==0.19.1 torchaudio==2.4.1 --index-url https://download.pytorch.org/whl/cu121

log "Installing xformers for InfiniteTalk..."
pip install xformers==0.0.28 --index-url https://download.pytorch.org/whl/cu121

# Install InfiniteTalk dependencies from requirements.txt and additional ones discovered
log "Installing InfiniteTalk dependencies..."
pip install -r requirements.txt

log "Installing additional dependencies for complete functionality..."
pip install soundfile librosa einops huggingface_hub attrs misaki num2words spacy phonemizer==3.3.0 espeakng_loader==0.1.3 scenedetect "moviepy==1.0.3"

log "Applying compatibility patch for misaki/phonemizer..."
# Patch misaki espeak.py to bypass phonemizer compatibility issues
cat > /tmp/patch_misaki.py << 'EOF'
import os

misaki_path = "/home/ubuntu/.conda/envs/infinitetalk/lib/python3.10/site-packages/misaki/espeak.py"

# Check if file exists
if not os.path.exists(misaki_path):
    print(f"Misaki file not found at {misaki_path}, skipping patch")
    exit(0)

# Read the original file
with open(misaki_path, "r") as f:
    content = f.read()

# Remove problematic phonemizer/espeakng_loader lines
content = content.replace("from phonemizer.backend.espeak.wrapper import EspeakWrapper", "# Phonemizer import patched")
content = content.replace("import espeakng_loader", "# espeakng_loader import patched")
content = content.replace("EspeakWrapper.set_data_path(espeakng_loader.get_data_path())", "# Data path setting patched")
content = content.replace("EspeakWrapper.set_library(espeakng_loader.get_library_path())", "# Library path setting patched")

# Handle the AttributeError issue with EspeakWrapper.set_data_path
if "EspeakWrapper.set_data_path" in content:
    content = content.replace("EspeakWrapper.set_data_path", "# EspeakWrapper.set_data_path")

# Write the patched file
with open(misaki_path, "w") as f:
    f.write(content)

print("Misaki compatibility patch applied successfully")
EOF

python /tmp/patch_misaki.py || log "WARNING: Misaki patch failed, continuing setup..."

log "Downloading spacy English model..."
python -m spacy download en_core_web_sm

# Install additional system dependencies with conda
log "Installing conda dependencies..."
/opt/miniconda3/bin/conda install -c conda-forge ffmpeg -y

# Verify InfiniteTalk installation
log "Verifying InfiniteTalk installation..."
python -c "import torch; print('PyTorch version:', torch.__version__); print('CUDA available:', torch.cuda.is_available()); print('GPU count:', torch.cuda.device_count())" || log "WARNING: CUDA verification failed"
log "Testing InfiniteTalk import..."
python -c "import wan; print('✅ InfiniteTalk imports successfully!')" || log "WARNING: InfiniteTalk import test failed, but continuing setup..."

# Set up S3 sync for models
log "Setting up S3 sync for models..."

# Create directory for models
log "Creating models directory at /app/models..."
mkdir -p /app/models

# Configure AWS CLI region
aws configure set region $AWS_REGION

# Sync models from S3 bucket with retry logic
log "Syncing models from S3 bucket: s3://$S3_MODEL_BUCKET"
log "This may take some time depending on the size of your models..."

# Test S3 access first
log "Testing S3 access..."
if ! aws s3 ls "s3://$S3_MODEL_BUCKET" >/dev/null 2>&1; then
    log "WARNING: Cannot access S3 bucket s3://$S3_MODEL_BUCKET"
    log "Please ensure AWS credentials are configured or instance has IAM role"
    log "Continuing setup without S3 sync..."
    touch /app/models/.s3_sync_skipped
    return 0
fi

sync_s3_models() {
    local max_attempts=3

    for attempt in $(seq 1 $max_attempts); do
        log "Attempting S3 sync (attempt $attempt/$max_attempts)..."

        # Get initial directory size for progress tracking
        local initial_size=$(du -sb /app/models 2>/dev/null | cut -f1 || echo "0")

        # Show what will be synced first
        log "Checking what needs to be synced..."
        local sync_preview=$(aws s3 sync "s3://$S3_MODEL_BUCKET" /app/models --dryrun 2>/dev/null | wc -l)
        if [ "$sync_preview" -gt 0 ]; then
            log "Found $sync_preview files to sync from S3"
        else
            log "All files are already up to date"
            return 0
        fi

        # Start the sync with progress monitoring
        log "Starting S3 sync with progress reporting..."
        log "Note: Progress will be shown for each file transfer"

        # Record start time for speed calculation
        local start_time=$(date +%s)

        # Run the sync with progress (removing --no-progress flag)
        if aws s3 sync "s3://$S3_MODEL_BUCKET" /app/models --delete 2>&1 | while read line; do
            # Parse and display download progress
            if echo "$line" | grep -q "download:"; then
                local filename=$(echo "$line" | sed 's/.*download: s3:\/\/[^\/]*\/\(.*\) to .*/\1/')
                log "⬇️  Downloading: $filename"
            elif echo "$line" | grep -q "Completed"; then
                # Extract transfer info if available
                log "✅ $line"
            elif echo "$line" | grep -q "upload:"; then
                log "⬆️  $line"
            elif echo "$line" | grep -q "delete:"; then
                log "🗑️  $line"
            elif [ -n "$line" ]; then
                # Show other relevant output
                log "$line"
            fi
        done; then
            # Calculate final statistics
            local end_time=$(date +%s)
            local duration=$((end_time - start_time))
            local final_size=$(du -sb /app/models 2>/dev/null | cut -f1 || echo "0")
            local transferred_bytes=$((final_size - initial_size))

            log "S3 sync completed successfully on attempt $attempt"

            # Show transfer statistics
            if [ $duration -gt 0 ] && [ $transferred_bytes -gt 0 ]; then
                local speed_bps=$((transferred_bytes / duration))
                local speed_mbps=$((speed_bps / 1024 / 1024))
                local transferred_mb=$((transferred_bytes / 1024 / 1024))
                log "📊 Transfer stats: ${transferred_mb}MB in ${duration}s (avg: ${speed_mbps}MB/s)"
            fi

            return 0
        else
            log "S3 sync attempt $attempt failed, error code: $?"
            if [ $attempt -lt $max_attempts ]; then
                log "Retrying in 30 seconds..."
                sleep 30
            fi
        fi
    done

    log "ERROR: S3 sync failed after $max_attempts attempts"
    return 1
}

# Perform the sync
if sync_s3_models; then
    log "Models synced successfully from S3"
    log "Model directory contents:"
    ls -la /app/models
else
    log "WARNING: S3 sync failed, continuing with setup but models may not be available"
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

# Models are now synced from S3, no need to download
log "Models directory setup completed via S3 sync"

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

# Set ownership and permissions
chown -R ubuntu:ubuntu /app
chmod -R 755 /app
# Ensure ubuntu user can write to conda environments
chown -R ubuntu:ubuntu /opt/miniconda3 2>/dev/null || true

# Setup CUDA environment variables
log "Setting up CUDA environment variables..."
echo 'export CUDA_HOME=/usr/local/cuda-12.0' >> /etc/environment
echo 'export PATH=$PATH:/usr/local/cuda-12.0/bin' >> /etc/environment
echo 'export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:/usr/local/cuda-12.0/lib64' >> /etc/environment

# Add CUDA environment to user profiles
cat >> /home/ubuntu/.bashrc << 'CUDA_ENV'
# CUDA environment
export CUDA_HOME=/usr/local/cuda-12.0
export PATH=$PATH:/usr/local/cuda-12.0/bin
export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:/usr/local/cuda-12.0/lib64
CUDA_ENV

# Create NVIDIA driver persistence daemon config
log "Configuring NVIDIA persistence daemon..."
systemctl enable nvidia-persistenced
systemctl start nvidia-persistenced

# Verify GPU is available after reboot by creating a verification script
cat > /app/verify_gpu.sh << 'GPU_VERIFY'
#!/bin/bash
log() {
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] $1"
}

log "Verifying GPU setup..."
if nvidia-smi > /dev/null 2>&1; then
    log "✅ NVIDIA driver working correctly"
    nvidia-smi

    # Test CUDA with Python
    if python3 -c "import torch; print(f'CUDA available: {torch.cuda.is_available()}'); print(f'GPU count: {torch.cuda.device_count()}')"; then
        log "✅ CUDA and PyTorch GPU support working"
    else
        log "⚠️ CUDA/PyTorch GPU test failed"
    fi
else
    log "❌ NVIDIA driver not working - may need reboot"
    log "Run 'sudo reboot' and then run this script again"
fi
GPU_VERIFY

chmod +x /app/verify_gpu.sh

log "GPU setup completed. Note: A reboot may be required for GPU drivers to function properly."
log "After reboot, run '/app/verify_gpu.sh' to verify GPU functionality."

# Mark setup as complete
touch "$SETUP_COMPLETE_FLAG"

log "Setup complete! Available environments:"
echo "- VibeVoice: /app/activate_vibevoice.sh"
echo "- InfiniteTalk: /app/activate_infinitetalk.sh"
echo "- Example scripts: /app/vibevoice_example.sh, /app/infinitetalk_example.sh"

echo "[$(date +'%Y-%m-%d %H:%M:%S')] EC2 AI environment setup completed successfully!"
