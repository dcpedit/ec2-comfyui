#!/bin/bash
set -euo pipefail

# Install ComfyUI Custom Nodes
# This script installs the custom nodes used in the Dockerfile

log() {
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] $1"
}

log "Installing ComfyUI custom nodes..."

# Check if ComfyUI is installed
if [ ! -d "/app/ComfyUI" ]; then
    log "ERROR: ComfyUI not found at /app/ComfyUI"
    exit 1
fi

# Create custom_nodes directory if it doesn't exist
mkdir -p /app/ComfyUI/custom_nodes
cd /app/ComfyUI/custom_nodes

log "Cloning custom node repositories..."

# Clone each custom node (skip if already exists)
declare -a repos=(
    "https://github.com/Comfy-Org/ComfyUI-Manager.git"
    "https://github.com/city96/ComfyUI-GGUF.git"
    "https://github.com/kijai/ComfyUI-WanVideoWrapper.git"
    "https://github.com/kijai/ComfyUI-KJNodes.git"
    "https://github.com/Enemyx-net/VibeVoice-ComfyUI.git"
    "https://github.com/Fannovel16/ComfyUI-Frame-Interpolation.git"
    "https://github.com/kijai/ComfyUI-MelBandRoFormer.git"
    "https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite.git"
)

for repo in "${repos[@]}"; do
    repo_name=$(basename "$repo" .git)
    if [ -d "$repo_name" ]; then
        log "⏭️  Skipping $repo_name (already exists)"
    else
        log "📦 Cloning $repo_name..."
        git clone "$repo" || log "WARNING: Failed to clone $repo_name"
    fi
done

log "Installing requirements for custom nodes..."
# Install requirements for each custom node that has a requirements.txt
for node_dir in */; do
    if [ -f "${node_dir}requirements.txt" ]; then
        log "📋 Installing requirements for ${node_dir}..."
        pip3 install --break-system-packages -r "${node_dir}requirements.txt" || log "WARNING: Some requirements for ${node_dir} failed to install"
    else
        log "⏭️  No requirements.txt found for ${node_dir}"
    fi
done

log "✅ Custom nodes installation completed!"
log ""
log "Installed custom nodes:"
ls -1 /app/ComfyUI/custom_nodes/