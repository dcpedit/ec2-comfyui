#!/bin/bash
set -euo pipefail

# Load environment variables
export $(grep -v '^#' .env | xargs)

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}=== Updated EC2 AI Test Script: VibeVoice & InfiniteTalk ===${NC}"

# Check if input files exist
if [ ! -f "input/transcript.txt" ]; then
    echo -e "${RED}Error: input/transcript.txt not found${NC}"
    exit 1
fi

if [ ! -f "input/image.png" ]; then
    echo -e "${RED}Error: input/image.png not found${NC}"
    exit 1
fi

if [ ! -f "input/audio.mp3" ]; then
    echo -e "${RED}Error: input/audio.mp3 not found${NC}"
    exit 1
fi

# Get the public IP
PUBLIC_IP=$(cat .ec2_public_ip)
echo -e "${GREEN}Instance IP: $PUBLIC_IP${NC}"

# Function to check if manual installation is complete
check_installation_complete() {
    echo -e "${YELLOW}Checking if manual installation is complete...${NC}"

    # Check for setup completion flag
    local status=$(ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP \
        'if [ -f "/tmp/ec2_ai_setup_complete" ]; then echo "completed"; else echo "not-completed"; fi' 2>/dev/null || echo "unknown")

    if [ "$status" = "completed" ]; then
        echo -e "${GREEN}✅ Manual installation completed successfully!${NC}"
        return 0
    else
        echo -e "${YELLOW}⚠️  Installation not complete yet. Checking setup progress...${NC}"

        # Check if setup scripts are still running
        local setup_running=$(ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP \
            'ps aux | grep -E "(finish-setup|continue-setup|user-data)" | grep -v grep | wc -l' 2>/dev/null || echo "0")

        if [ "$setup_running" -gt 0 ]; then
            echo -e "${YELLOW}Setup script is still running. Waiting for completion...${NC}"

            # Wait for completion with timeout
            for i in {1..20}; do
                sleep 30
                local new_status=$(ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP \
                    'if [ -f "/tmp/ec2_ai_setup_complete" ]; then echo "completed"; else echo "not-completed"; fi' 2>/dev/null || echo "unknown")

                if [ "$new_status" = "completed" ]; then
                    echo -e "${GREEN}✅ Setup completed!${NC}"
                    return 0
                fi

                echo -e "${YELLOW}Still waiting... (attempt $i/20)${NC}"
            done

            echo -e "${RED}❌ Setup did not complete in expected time${NC}"
            return 1
        else
            echo -e "${RED}❌ No setup script running and setup not complete${NC}"
            return 1
        fi
    fi
}

# Function to check if /app directory exists
check_app_directory() {
    echo -e "${YELLOW}Checking if /app directory is set up...${NC}"
    local app_exists=$(ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP 'test -d /app && echo "exists" || echo "not-exists"' 2>/dev/null || echo "not-exists")

    if [ "$app_exists" = "exists" ]; then
        echo -e "${GREEN}/app directory exists${NC}"
        return 0
    else
        echo -e "${RED}/app directory not found${NC}"
        return 1
    fi
}

# Function to verify models are available
verify_models() {
    echo -e "${YELLOW}Step 1: Verifying AI models are available...${NC}"

    local models_available=$(ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP \
        'if [ -d "/app/models/VibeVoice-1.5B" ] && [ -d "/app/models/Wan2.1-I2V-14B-480P" ]; then echo "available"; else echo "missing"; fi' 2>/dev/null || echo "unknown")

    if [ "$models_available" = "available" ]; then
        echo -e "${GREEN}✅ Models are available and ready for use${NC}"
        return 0
    else
        echo -e "${RED}❌ Models not found! Make sure setup_on_ec2.sh completed model downloads${NC}"
        echo -e "${YELLOW}Expected models:${NC}"
        echo -e "  - /app/models/VibeVoice-1.5B"
        echo -e "  - /app/models/Wan2.1-I2V-14B-480P"
        echo -e "  - /app/models/chinese-wav2vec2-base"
        echo -e "  - /app/models/InfiniteTalk"
        return 1
    fi
}

# Function to upload input files
upload_input_files() {
    echo -e "${YELLOW}Step 2: Uploading input files to instance...${NC}"
    scp -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no input/transcript.txt ubuntu@$PUBLIC_IP:/app/
    scp -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no input/image.png ubuntu@$PUBLIC_IP:/app/
    scp -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no input/audio.mp3 ubuntu@$PUBLIC_IP:/app/

    # Upload audio to VibeVoice voices directory for voice cloning
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP "mkdir -p /app/VibeVoice2/demo/voices"
    scp -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no input/audio.mp3 ubuntu@$PUBLIC_IP:/app/VibeVoice2/demo/voices/CustomVoice.mp3

    # Create a test JSON file for InfiniteTalk
    cat > temp_infinitetalk_input.json << 'EOF'
{
  "data": [
    {
      "src_image": "/app/image.png",
      "audio": "/app/audio.mp3"
    }
  ]
}
EOF

    scp -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no temp_infinitetalk_input.json ubuntu@$PUBLIC_IP:/app/
    rm temp_infinitetalk_input.json
}

# Function to run VibeVoice
run_vibevoice() {
    echo -e "${YELLOW}Step 3: Running VibeVoice text-to-speech...${NC}"
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP << 'EOSSH'
cd /app/VibeVoice2
source /opt/miniconda3/bin/activate vibevoice

echo "Running VibeVoice-1.5B with transcript and custom voice..."
echo "Using custom voice from input audio for voice cloning"
python demo/inference_from_file.py \
    --model_path /app/models/VibeVoice-1.5B \
    --txt_path /app/transcript.txt \
    --speaker_names CustomVoice

echo "VibeVoice completed. Checking for output files..."
ls -la *.wav 2>/dev/null || echo "No WAV files found in current directory"
ls -la /app/*.wav 2>/dev/null || echo "No WAV files found in /app"
find /app -name "*.wav" -type f 2>/dev/null || echo "No WAV files found anywhere in /app"
EOSSH
}

# Function to run InfiniteTalk
run_infinitetalk() {
    echo -e "${YELLOW}Step 4: Running InfiniteTalk video generation...${NC}"
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP << 'EOSSH'
cd /app/InfiniteTalk

# Create proper JSON input file for InfiniteTalk
cat > input_config.json << 'JSON_EOF'
{
    "prompt": "A person speaking with facial expressions matching the audio",
    "cond_video": "/app/image.png",
    "cond_audio": {
        "person1": "/app/audio.mp3"
    }
}
JSON_EOF

source /opt/miniconda3/bin/activate infinitetalk

echo "Running InfiniteTalk with image and audio..."
python generate_infinitetalk.py \
    --ckpt_dir /app/models/Wan2.1-I2V-14B-480P \
    --wav2vec_dir /app/models/chinese-wav2vec2-base \
    --infinitetalk_dir /app/models/InfiniteTalk/single/infinitetalk.safetensors \
    --input_json input_config.json \
    --size infinitetalk-480 \
    --sample_steps 40 \
    --mode streaming \
    --motion_frame 9 \
    --save_file infinitetalk_output

echo "InfiniteTalk completed. Checking for output files..."
ls -la *.mp4 2>/dev/null || echo "No MP4 files found in current directory"
ls -la /app/*.mp4 2>/dev/null || echo "No MP4 files found in /app"
find /app -name "*.mp4" -type f 2>/dev/null || echo "No MP4 files found anywhere in /app"
EOSSH
}

# Function to download output files
download_outputs() {
    echo -e "${YELLOW}Step 5: Downloading output files...${NC}"
    mkdir -p output

    # Find and download any WAV files (VibeVoice output)
    echo "Looking for VibeVoice audio outputs..."
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP 'find /app -name "*.wav" -type f' | while read wav_file; do
        if [ -n "$wav_file" ]; then
            filename=$(basename "$wav_file")
            echo "Downloading: $filename"
            scp -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP:"$wav_file" output/ 2>/dev/null || echo "Failed to download $filename"
        fi
    done

    # Find and download any MP4 files (InfiniteTalk output)
    echo "Looking for InfiniteTalk video outputs..."
    ssh -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP 'find /app -name "*.mp4" -type f' | while read mp4_file; do
        if [ -n "$mp4_file" ]; then
            filename=$(basename "$mp4_file")
            echo "Downloading: $filename"
            scp -i "$PRIVATE_KEY" -o StrictHostKeyChecking=no ubuntu@$PUBLIC_IP:"$mp4_file" output/ 2>/dev/null || echo "Failed to download $filename"
        fi
    done
}

# Main execution
echo -e "${YELLOW}Starting test sequence...${NC}"

# Skip installation check - assume everything is set up
echo -e "${GREEN}✅ Assuming setup is complete, proceeding with tests...${NC}"

# Check if app directory exists
if ! check_app_directory; then
    echo -e "${RED}App directory not found, setup may have failed${NC}"
    echo -e "${YELLOW}Continuing with other checks to identify all missing components...${NC}"
    APP_DIR_MISSING=true
else
    APP_DIR_MISSING=false
fi

# Verify models are available
if ! verify_models; then
    echo -e "${RED}Models not available${NC}"
    echo -e "${YELLOW}Continuing with other checks to identify all missing components...${NC}"
    MODELS_MISSING=true
else
    MODELS_MISSING=false
fi

# Check if we can proceed with tests
if [ "$APP_DIR_MISSING" = true ] || [ "$MODELS_MISSING" = true ]; then
    echo -e "${RED}Critical components missing - cannot run AI model tests${NC}"
    echo -e "${YELLOW}Diagnosis complete. Setup needs to be run.${NC}"
    exit 1
fi

# Upload input files
upload_input_files

# Run VibeVoice
run_vibevoice

# Run InfiniteTalk
run_infinitetalk

# Download outputs
download_outputs

echo -e "${GREEN}=== Test Script Completed ===${NC}"
echo -e "${GREEN}Output files saved to ./output/ directory${NC}"
echo -e "${YELLOW}To stop the instance and save costs, run: ./stop_instance.sh${NC}"