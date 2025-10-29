#!/bin/bash
set -e

echo "=== Installing SageAttention v2 ==="

# Navigate to app directory
cd /app

# Clone SageAttention repository if it doesn't exist
if [ ! -d "SageAttention" ]; then
    echo "Cloning SageAttention repository..."
    git clone https://github.com/thu-ml/SageAttention.git
else
    echo "SageAttention repository already exists, updating..."
    cd SageAttention
    git pull
    cd /app
fi

# Activate ComfyUI virtual environment
echo "Activating ComfyUI virtual environment..."
source /app/ComfyUI/venv/bin/activate

# Navigate to SageAttention directory
cd /app/SageAttention

# Fix header file issue (missing newline at end of file)
echo "Fixing utils.cuh header file..."
sudo bash -c "echo >> /app/SageAttention/csrc/utils.cuh"

# Set environment variables for parallel compilation
# CRITICAL: Set TORCH_CUDA_ARCH_LIST for L4 GPU (compute capability 8.9)
export TORCH_CUDA_ARCH_LIST="8.9"
export MAX_JOBS=4
export NVCC_APPEND_FLAGS="--threads 4"

# Install SageAttention
echo "Installing SageAttention v2 (this may take 15-25 minutes for L4 GPU)..."
pip install -e . --no-build-isolation

# Verify installation
echo ""
echo "=== Verifying Installation ==="
python -c "import torch; import sageattention; print('✓ SageAttention successfully installed'); print('✓ CUDA available:', torch.cuda.is_available()); print('✓ GPU:', torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'N/A')"

# Test functionality
echo ""
echo "=== Testing SageAttention ==="
python -c "import torch; from sageattention import sageattn; q = torch.randn(1, 8, 1024, 64, dtype=torch.float16, device='cuda'); k = torch.randn(1, 8, 1024, 64, dtype=torch.float16, device='cuda'); v = torch.randn(1, 8, 1024, 64, dtype=torch.float16, device='cuda'); out = sageattn(q, k, v); print(f'✓ SageAttention test passed! Output shape: {out.shape}')"

echo ""
echo "=== Installation Complete ==="
echo "SageAttention v2 is now installed in the ComfyUI virtual environment."
echo "If ComfyUI is running, restart it to use the new installation:"
echo "  pkill -f 'python main.py' && /app/start_comfyui.sh"
