#!/bin/bash
set -euo pipefail

# Define S3 bucket and AWS Region - should be set via environment variable or default
S3_MODEL_BUCKET="${S3_MODEL_BUCKET:-comfyui-models-archive-1758833402}"
AWS_REGION="${AWS_REGION:-us-east-1}"

# Check if setup already completed
SETUP_COMPLETE_FLAG="/tmp/comfyui_setup_complete"
if [ -f "$SETUP_COMPLETE_FLAG" ]; then
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] Setup already completed, exiting..."
    exit 0
fi

echo "[$(date +'%Y-%m-%d %H:%M:%S')] Starting ComfyUI setup on EC2..."
echo "[$(date +'%Y-%m-%d %H:%M:%S')] Using S3 bucket: $S3_MODEL_BUCKET"

# Define log function
log() {
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] $1"
}

# Update system
log "Updating system packages..."
apt-get update && apt-get upgrade -y

# Install basic dependencies
log "Installing system dependencies..."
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
    ninja-build

# Skip pip upgrade - Ubuntu 24.04 manages pip via apt
log "Using system pip (Ubuntu 24.04 managed)..."
python3 -m pip --version

# Install AWS CLI v2 (skip if already exists)
if ! command -v aws &> /dev/null; then
    log "Installing AWS CLI v2..."
    cd /tmp
    curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
    unzip awscliv2.zip
    ./aws/install
    rm -rf aws awscliv2.zip
else
    log "AWS CLI already installed, skipping..."
fi

# Skip nvidia-container-toolkit - not needed for direct ComfyUI installation
log "Skipping nvidia-container-toolkit (only needed for Docker GPU support)..."

# Create app directory with proper permissions
log "Creating application directory..."
mkdir -p /app
chown -R ubuntu:ubuntu /app
cd /app

# Clone ComfyUI repository (skip if already exists)
log "Cloning ComfyUI repository..."
if [ ! -d "ComfyUI" ]; then
    if ! git clone https://github.com/comfyanonymous/ComfyUI.git; then
        log "ERROR: Failed to clone ComfyUI repository"
        exit 1
    fi
else
    log "ComfyUI repository already exists, skipping..."
fi

# Verify Python version
log "Using system Python..."
python3 --version

# Install PyTorch with CUDA support (nightly build for latest features)
log "Installing PyTorch nightly with CUDA 12.1 support..."
pip3 install --break-system-packages --pre torch torchvision torchaudio --index-url https://download.pytorch.org/whl/nightly/cu121

# Install xformers
log "Installing xformers..."
pip3 install --break-system-packages xformers==0.0.29.post1 --index-url https://download.pytorch.org/whl/cu121

# Install ComfyUI requirements
log "Installing ComfyUI dependencies..."
cd /app/ComfyUI
pip3 install --break-system-packages --ignore-installed -r requirements.txt

# Install additional useful dependencies
log "Installing additional dependencies..."
pip3 install --break-system-packages --ignore-installed \
    transformers \
    diffusers \
    safetensors \
    accelerate \
    peft \
    opencv-python \
    scipy \
    pillow \
    einops \
    kornia \
    spandrel \
    torchsde

# Install custom nodes
log "Installing ComfyUI custom nodes..."
cd /app/ComfyUI/custom_nodes

log "Cloning custom node repositories..."
git clone https://github.com/Comfy-Org/ComfyUI-Manager.git
git clone https://github.com/city96/ComfyUI-GGUF.git
git clone https://github.com/kijai/ComfyUI-WanVideoWrapper.git
git clone https://github.com/kijai/ComfyUI-KJNodes.git
git clone https://github.com/Enemyx-net/VibeVoice-ComfyUI.git
git clone https://github.com/Fannovel16/ComfyUI-Frame-Interpolation.git
git clone https://github.com/kijai/ComfyUI-MelBandRoFormer.git
git clone https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite.git

log "Installing requirements for custom nodes..."
# Install requirements for each custom node that has a requirements.txt
for node_dir in */; do
    if [ -f "${node_dir}requirements.txt" ]; then
        log "Installing requirements for ${node_dir}..."
        pip3 install --break-system-packages -r "${node_dir}requirements.txt" || log "WARNING: Some requirements for ${node_dir} failed to install"
    fi
done

cd /app/ComfyUI

# Setup CUDA environment for flash-attention compilation
log "Setting up CUDA environment variables..."
export CUDA_HOME=/usr/local/cuda
export PATH=$CUDA_HOME/bin:$PATH
export LD_LIBRARY_PATH=$CUDA_HOME/lib64:${LD_LIBRARY_PATH:-}

# Verify nvcc is available and set CUDA_HOME correctly
log "Verifying NVCC compiler..."
if [ -f "/usr/bin/nvcc" ]; then
    # Ubuntu 24.04 installs nvcc in /usr/bin
    export CUDA_HOME=/usr
    export PATH=/usr/bin:$PATH
    export LD_LIBRARY_PATH=/usr/lib/x86_64-linux-gnu:${LD_LIBRARY_PATH:-}
    log "Found nvcc at /usr/bin/nvcc, setting CUDA_HOME=/usr"
elif [ -f "/usr/local/cuda/bin/nvcc" ]; then
    export CUDA_HOME=/usr/local/cuda
    export PATH=$CUDA_HOME/bin:$PATH
    export LD_LIBRARY_PATH=$CUDA_HOME/lib64:${LD_LIBRARY_PATH:-}
    log "Found nvcc at /usr/local/cuda/bin/nvcc"
elif [ -f "/usr/local/cuda-12.0/bin/nvcc" ]; then
    export CUDA_HOME=/usr/local/cuda-12.0
    export PATH=$CUDA_HOME/bin:$PATH
    export LD_LIBRARY_PATH=$CUDA_HOME/lib64:${LD_LIBRARY_PATH:-}
    log "Found nvcc at /usr/local/cuda-12.0/bin/nvcc"
else
    log "ERROR: Could not locate nvcc compiler"
    exit 1
fi

nvcc --version || log "WARNING: nvcc version check failed"

# Install ninja build tool for faster flash-attention compilation
log "Installing ninja build tool..."
pip3 install --break-system-packages ninja packaging wheel

# Install flash-attention 2 (requires nvcc compiler)
log "Installing flash-attention-2 from source (this may take 10-15 minutes)..."
# Compile from source to ensure compatibility with PyTorch 2.5.1
# Use MAX_JOBS=4 to limit parallel compilation and avoid OOM errors
MAX_JOBS=4 CUDA_HOME=$CUDA_HOME pip3 install --break-system-packages flash-attn --no-binary flash-attn --no-build-isolation

log "Verifying flash-attention installation..."
python3 -c "import flash_attn; print('flash-attention version:', flash_attn.__version__)" || log "WARNING: flash-attention import failed, but continuing setup..."

# Test flash-attention CUDA functionality
log "Testing flash-attention CUDA functionality..."
python3 << 'EOF'
import torch
import flash_attn
if torch.cuda.is_available():
    try:
        from flash_attn import flash_attn_func
        x = torch.randn(1, 8, 512, 64, device='cuda', dtype=torch.float16)
        out = flash_attn_func(x, x, x)
        print(f'✅ Flash Attention CUDA test passed: {out.shape}')
    except Exception as e:
        print(f'⚠️ Flash Attention CUDA test failed: {e}')
EOF

# Install Sage Attention
log "Installing Sage Attention (triton + sageattention)..."
pip3 install --break-system-packages triton sageattention

# Test Sage Attention installation
log "Testing Sage Attention installation..."
python3 << 'EOF'
try:
    import sageattention
    from sageattention import sageattn
    print('✅ Sage Attention imported successfully')
    print('Available functions:', [x for x in dir(sageattention) if not x.startswith('_')])
except Exception as e:
    print(f'⚠️ Sage Attention import failed: {e}')
EOF

# Verify PyTorch CUDA availability
log "Verifying PyTorch installation..."
python3 -c "import torch; print('PyTorch version:', torch.__version__); print('CUDA available:', torch.cuda.is_available()); print('GPU count:', torch.cuda.device_count())" || log "WARNING: CUDA verification failed"

# Configure AWS CLI region
log "Configuring AWS CLI..."
aws configure set region $AWS_REGION

# Set up S3 sync for models
log "Setting up model storage..."
mkdir -p /app/ComfyUI/models

# Test S3 access first
log "Testing S3 access..."
if ! aws s3 ls "s3://$S3_MODEL_BUCKET" >/dev/null 2>&1; then
    log "WARNING: Cannot access S3 bucket s3://$S3_MODEL_BUCKET"
    log "Please ensure AWS credentials are configured or instance has IAM role"
    log "Continuing setup without S3 sync..."
    touch /app/ComfyUI/models/.s3_sync_skipped
else
    # Sync models from S3
    log "Syncing models from S3 bucket: s3://$S3_MODEL_BUCKET"
    log "This may take some time depending on model sizes..."

    # Run sync with progress
    if aws s3 sync "s3://$S3_MODEL_BUCKET/comfyui/models" /app/ComfyUI/models 2>&1 | while read line; do
        if echo "$line" | grep -q "download:"; then
            local filename=$(echo "$line" | sed 's/.*download: s3:\/\/[^\/]*\/\(.*\) to .*/\1/')
            log "⬇️  Downloading: $filename"
        elif [ -n "$line" ]; then
            log "$line"
        fi
    done; then
        log "✅ Models synced successfully from S3"
        log "Model directory contents:"
        ls -la /app/ComfyUI/models
    else
        log "WARNING: S3 sync failed, continuing setup but models may not be available"
    fi
fi

# Create ComfyUI startup script
log "Creating ComfyUI startup script..."
cat > /app/start_comfyui.sh << 'COMFYUI_START'
#!/bin/bash
# Start ComfyUI server

# Set standard PATH (includes gcc and other tools)
export PATH=/usr/local/cuda-12.1/bin:/usr/bin:/bin:/usr/local/bin:$PATH
export CC=/usr/bin/gcc

# Set CUDA 12.1 environment variables
export CUDA_HOME=/usr/local/cuda-12.1
export LD_LIBRARY_PATH=/usr/local/cuda-12.1/lib64:${LD_LIBRARY_PATH:-}

log() {
    echo "[$(/usr/bin/date +'%Y-%m-%d %H:%M:%S')] $1"
}

log "Starting ComfyUI server with Sage Attention..."
cd /app/ComfyUI

PUBLIC_IP=$(/usr/bin/curl -s http://169.254.169.254/latest/meta-data/public-ipv4 2>/dev/null)
if [ -z "$PUBLIC_IP" ]; then
    PUBLIC_IP="YOUR_EC2_IP"
fi

log "ComfyUI will be available at http://${PUBLIC_IP}:8188"
log "Press Ctrl+C to stop the server"
log ""

# Start ComfyUI with Sage Attention enabled
/usr/bin/python3 main.py --listen 0.0.0.0 --port 8188 --use-sage-attention
COMFYUI_START

chmod +x /app/start_comfyui.sh

# Create a systemd service for ComfyUI (optional - for auto-start)
log "Creating systemd service for ComfyUI..."
cat > /etc/systemd/system/comfyui.service << 'COMFYUI_SERVICE'
[Unit]
Description=ComfyUI Service
After=network.target

[Service]
Type=simple
User=ubuntu
WorkingDirectory=/app/ComfyUI
Environment="PATH=/usr/local/cuda-12.1/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
Environment="CC=/usr/bin/gcc"
Environment="CUDA_HOME=/usr/local/cuda-12.1"
Environment="LD_LIBRARY_PATH=/usr/local/cuda-12.1/lib64"
ExecStart=/usr/bin/python3 main.py --listen 0.0.0.0 --port 8188 --use-sage-attention
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
COMFYUI_SERVICE

# Don't enable by default - let user decide
# systemctl enable comfyui.service
log "ComfyUI systemd service created (not enabled by default)"
log "To enable auto-start: sudo systemctl enable comfyui.service"
log "To start now: sudo systemctl start comfyui.service"

# Setup CUDA environment variables permanently
log "Setting up permanent CUDA environment variables..."
echo 'export CUDA_HOME=/usr/local/cuda' >> /etc/environment
echo 'export PATH=$PATH:/usr/local/cuda/bin' >> /etc/environment
echo 'export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:/usr/local/cuda/lib64' >> /etc/environment

# Add CUDA environment to user profiles
cat >> /home/ubuntu/.bashrc << 'CUDA_ENV'
# CUDA environment
export CUDA_HOME=/usr/local/cuda
export PATH=$PATH:/usr/local/cuda/bin
export LD_LIBRARY_PATH=$LD_LIBRARY_PATH:/usr/local/cuda/lib64
CUDA_ENV

# Create NVIDIA driver persistence daemon config
log "Configuring NVIDIA persistence daemon..."
systemctl enable nvidia-persistenced
systemctl start nvidia-persistenced

# Verify GPU is available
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

# Set ownership and permissions
log "Setting file permissions..."
chown -R ubuntu:ubuntu /app
chmod -R 755 /app

log "GPU setup completed. Note: A reboot may be required for GPU drivers to function properly."
log "After reboot, run '/app/verify_gpu.sh' to verify GPU functionality."

# Mark setup as complete
touch "$SETUP_COMPLETE_FLAG"

log "Setup complete! ComfyUI is ready to use."
echo ""
echo "=== ComfyUI Setup Summary ==="
echo "Installation directory: /app/ComfyUI"
echo "Models directory: /app/ComfyUI/models"
echo "Start script: /app/start_comfyui.sh"
echo "GPU verification: /app/verify_gpu.sh"
echo ""
echo "To start ComfyUI:"
echo "  /app/start_comfyui.sh"
echo "  OR"
echo "  sudo systemctl start comfyui.service"
echo ""
echo "ComfyUI will be accessible at: http://YOUR_IP:8188"
echo ""

echo "[$(date +'%Y-%m-%d %H:%M:%S')] ComfyUI setup completed successfully!"