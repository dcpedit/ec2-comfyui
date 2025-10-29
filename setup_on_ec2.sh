#!/bin/bash
set -euo pipefail

# Define AWS Region - should be set via environment variable or default
AWS_REGION="${AWS_REGION:-us-east-1}"

# Check if setup already completed
SETUP_COMPLETE_FLAG="/tmp/comfyui_setup_complete"
if [ -f "$SETUP_COMPLETE_FLAG" ]; then
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] Setup already completed, exiting..."
    exit 0
fi

echo "[$(date +'%Y-%m-%d %H:%M:%S')] Starting ComfyUI setup on EC2..."

# Define log function
log() {
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] $1"
}

# Install python3-venv if not available
if ! dpkg -l | grep -q python3-venv; then
    log "Installing python3-venv..."
    apt-get update
    apt-get install -y python3-venv python3-pip
else
    log "python3-venv already available"
fi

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

cd /app/ComfyUI

# Create virtual environment
log "Creating Python virtual environment..."
if [ ! -d "venv" ]; then
    python3 -m venv venv
    log "Virtual environment created"
else
    log "Virtual environment already exists, skipping..."
fi

# Activate virtual environment
log "Activating virtual environment..."
source venv/bin/activate

# Upgrade pip in venv
log "Upgrading pip..."
pip install --upgrade pip

# Install ComfyUI base requirements
log "Installing ComfyUI base requirements..."
if [ -f "requirements.txt" ]; then
    pip install -r requirements.txt || log "WARNING: Some ComfyUI requirements failed to install"
else
    log "WARNING: ComfyUI requirements.txt not found"
fi

# Verify critical PyTorch packages
log "Verifying PyTorch installation..."
python -c "import torch, torchvision, torchaudio; print('PyTorch packages verified')" || {
    log "WARNING: PyTorch verification failed, attempting individual installation..."
    pip install torch torchvision torchaudio
}

# Install custom nodes
log "Installing ComfyUI custom nodes..."
cd /app/ComfyUI/custom_nodes

log "Cloning custom node repositories..."
[ ! -d "ComfyUI-Manager" ] && git clone https://github.com/Comfy-Org/ComfyUI-Manager.git || log "ComfyUI-Manager already exists, skipping..."
[ ! -d "ComfyUI-GGUF" ] && git clone https://github.com/city96/ComfyUI-GGUF.git || log "ComfyUI-GGUF already exists, skipping..."
[ ! -d "ComfyUI-WanVideoWrapper" ] && git clone https://github.com/kijai/ComfyUI-WanVideoWrapper.git || log "ComfyUI-WanVideoWrapper already exists, skipping..."
[ ! -d "ComfyUI-KJNodes" ] && git clone https://github.com/kijai/ComfyUI-KJNodes.git || log "ComfyUI-KJNodes already exists, skipping..."
[ ! -d "VibeVoice-ComfyUI" ] && git clone https://github.com/Enemyx-net/VibeVoice-ComfyUI.git || log "VibeVoice-ComfyUI already exists, skipping..."
[ ! -d "ComfyUI-Frame-Interpolation" ] && git clone https://github.com/Fannovel16/ComfyUI-Frame-Interpolation.git || log "ComfyUI-Frame-Interpolation already exists, skipping..."
[ ! -d "ComfyUI-MelBandRoFormer" ] && git clone https://github.com/kijai/ComfyUI-MelBandRoFormer.git || log "ComfyUI-MelBandRoFormer already exists, skipping..."
[ ! -d "ComfyUI-VideoHelperSuite" ] && git clone https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite.git || log "ComfyUI-VideoHelperSuite already exists, skipping..."

log "Installing requirements for custom nodes..."
# Install requirements for each custom node that has a requirements.txt
for node_dir in */; do
    if [ -f "${node_dir}requirements.txt" ]; then
        log "Installing requirements for ${node_dir}..."
        pip install -r "${node_dir}requirements.txt" || log "WARNING: Some requirements for ${node_dir} failed to install"
    fi
done

cd /app/ComfyUI

# Configure AWS CLI region
log "Configuring AWS CLI..."
aws configure set region $AWS_REGION

# Install Sage Attention
log "Installing Sage Attention (triton + sageattention)..."
pip install triton onnxruntime-gpu==1.22.0
# Install sageattention without build isolation so it can access torch
pip install --no-build-isolation sageattention

# Test Sage Attention installation
log "Testing Sage Attention installation..."
python << 'EOF'
try:
    import sageattention
    from sageattention import sageattn
    print('✅ Sage Attention imported successfully')
    print('Available functions:', [x for x in dir(sageattention) if not x.startswith('_')])
except Exception as e:
    print(f'⚠️ Sage Attention import failed: {e}')
EOF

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

# Activate virtual environment
source venv/bin/activate

PUBLIC_IP=$(/usr/bin/curl -s http://169.254.169.254/latest/meta-data/public-ipv4 2>/dev/null)
if [ -z "$PUBLIC_IP" ]; then
    PUBLIC_IP="YOUR_EC2_IP"
fi

log "ComfyUI will be available at http://${PUBLIC_IP}:8188"
log "Press Ctrl+C to stop the server"
log ""

# Start ComfyUI with Sage Attention enabled
python main.py --listen 0.0.0.0 --port 8188 --use-sage-attention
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
ExecStart=/app/ComfyUI/venv/bin/python main.py --listen 0.0.0.0 --port 8188 --use-sage-attention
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

# Set ownership and permissions
log "Setting file permissions..."
chown -R ubuntu:ubuntu /app
chmod -R 755 /app

# Ensure models directory exists
log "Creating models directory..."
mkdir -p /app/ComfyUI/models
chown -R ubuntu:ubuntu /app/ComfyUI/models

# Mark setup as complete
touch "$SETUP_COMPLETE_FLAG"

log "Setup complete! ComfyUI is ready to use."
echo ""
echo "=== ComfyUI Setup Summary ==="
echo "Installation directory: /app/ComfyUI"
echo "Models directory: /app/ComfyUI/models"
echo "Start script: /app/start_comfyui.sh"
echo ""
echo "To start ComfyUI:"
echo "  /app/start_comfyui.sh"
echo "  OR"
echo "  sudo systemctl start comfyui.service"
echo ""
echo "ComfyUI will be accessible at: http://YOUR_IP:8188"
echo ""

echo "[$(date +'%Y-%m-%d %H:%M:%S')] ComfyUI setup completed successfully!"