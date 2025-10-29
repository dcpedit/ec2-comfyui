# ComfyUI InfiniteTalk Web Interface

A single-page web application for interfacing with ComfyUI's InfiniteTalk workflow. This webapp generates talking videos from static images and audio files.

## Features

- **File Upload**: Upload images and audio files directly to ComfyUI server
- **Real-time Progress Monitoring**: WebSocket connection shows live execution status
- **Parameter Customization**: Modify all key workflow parameters through the UI
- **Video Preview & Download**: View generated videos and download them directly
- **Error Handling**: Clear error messages and connection status indicators
- **Execution Logging**: Detailed execution log for debugging

## Prerequisites

1. **ComfyUI Server**: A running ComfyUI instance with the InfiniteTalk workflow support
   - **IMPORTANT**: Must be started with CORS enabled: `--enable-cors-header`
   - Full command: `python main.py --listen 0.0.0.0 --enable-cors-header`
2. **Required Models**: The following models must be available on your ComfyUI server:
   - `Wan2_1-InfiniteTalk_Single_Q4_K_M.gguf`
   - `wan2.1-i2v-14b-480p-Q4_K_M.gguf`
   - `Wan2_1_VAE_bf16.safetensors`
   - `clip_vision_h.safetensors`
   - `umt5-xxl-enc-bf16.safetensors`
   - `lightx2v_I2V_14B_480p_cfg_step_distill_rank64_bf16.safetensors`
   - `wav2vec2-chinese-base_fp16.safetensors`
   - `MelBandRoformer_fp16.safetensors`

3. **Web Server**: Any simple HTTP server (Python's built-in server works great)

## Setup

### 1. Configure ComfyUI Server URL

- Open the webapp in your browser
- Enter the full ComfyUI URL in the "ComfyUI URL" field (e.g., `http://13.222.181.190:8188`)
- Click "Test Connection" to verify connectivity

**Supported URL Formats:**
- `http://13.222.181.190:8188` (recommended)
- `https://my-comfy-server.com:8188`
- `13.222.181.190:8188` (http:// will be added automatically)

### 2. Start Web Server

Navigate to the `webapp-example` directory and start a local web server:

```bash
cd webapp-example

# Python 3
python3 -m http.server 8080

# Python 2
python -m SimpleHTTPServer 8080

# Node.js (if you have npx)
npx http-server -p 8080

# PHP
php -S localhost:8080
```

### 3. Open in Browser

Navigate to: `http://localhost:8080`

## Usage

### Basic Workflow

1. **Test Connection**
   - Click "Test Connection" to verify ComfyUI is reachable
   - Status indicator will turn green when connected

2. **Upload or Select Files**
   - **Input Image**:
     - Option 1: Enter filename of an existing image on the server
     - Option 2: Click "Choose File" and upload a new image
   - **Audio File**:
     - Option 1: Enter filename of existing audio on the server
     - Option 2: Click "Choose File" and upload a new audio file
   - Files are uploaded to ComfyUI's `input/` directory

3. **Configure Parameters**
   - **Positive Prompt**: Describe the desired video (e.g., "a man is talking")
   - **Negative Prompt**: Describe what to avoid
   - **Width/Height**: Video dimensions (recommended: 512x512)

4. **Advanced Settings** (Optional)
   - **Seed**: Random seed for reproducibility (click "Random" for a new seed)
   - **Steps**: Number of diffusion steps (default: 6)
   - **CFG Scale**: Classifier-free guidance scale (default: 1.0)
   - **Shift**: Shift parameter for the model (default: 11)
   - **Max Frames**: Maximum number of frames to generate (default: 275)
   - **Frame Rate**: Output video FPS (default: 25)
   - **Scheduler**: Sampling scheduler (default: dpm++_sde)

5. **Generate Video**
   - Click "Generate Video"
   - Monitor progress in real-time
   - Wait for completion (this can take several minutes)

6. **View & Download**
   - Preview the generated video in the output panel
   - Click "Download Video" to save it locally

### Tips

- **First Generation**: The first video generation will be slower as models are loaded
- **Seed Randomization**: Click "Random" next to the seed field for different results
- **Monitor Execution Log**: Check the bottom panel for detailed execution information
- **CORS Issues**: If you encounter CORS errors, ensure ComfyUI is started with `--listen 0.0.0.0`

## File Structure

```
webapp-example/
├── index.html                      # Main SPA application
├── workflow.json                   # InfiniteTalk workflow definition
├── README.md                       # This file
└── ComfyUI_API_Documentation.md   # Complete API reference
```

## Customization

### Modifying the Workflow

To use a different workflow:

1. Export your workflow from ComfyUI UI: **File → Export (API)**
2. Replace `workflow.json` with your exported JSON
3. Update the form inputs in `index.html` to match your workflow parameters
4. Update the workflow node mapping in the `submitWorkflow()` function

### Adding New Parameters

To expose additional workflow parameters:

1. Add an HTML form input in the Parameters section
2. Read the value in the `submitWorkflow()` function
3. Map it to the appropriate node in the workflow object

Example:
```javascript
// Add to form values
const params = {
    // ... existing params
    myNewParam: document.getElementById('myNewParam').value
};

// Map to workflow node
workflow["NODE_ID"].inputs.param_name = params.myNewParam;
```

## Troubleshooting

### CORS Error (Cannot connect to ComfyUI)

**Symptoms**: Error message says "This looks like a CORS (Cross-Origin) issue"

**Solution**: Restart ComfyUI with CORS enabled:
```bash
# SSH into your server
ssh your-server

# Stop ComfyUI (Ctrl+C if running in foreground)

# Restart with CORS enabled
python main.py --listen 0.0.0.0 --enable-cors-header
```

**Why**: Browsers block cross-origin requests for security. When the webapp runs on `localhost:8080` and tries to connect to a different domain/IP, CORS headers are required.

### Connection Failed (Other Reasons)
- **Check ComfyUI is running**: `curl http://YOUR_URL/system_stats`
- **Verify URL**: Ensure the URL in the ComfyUI URL field is correct and includes the protocol (http:// or https://)
- **Check firewall**: Port 8188 must be accessible from your machine
- **Check network**: Ensure your EC2 security group allows inbound traffic on port 8188

### Workflow Errors
- **Check model files**: Ensure all required models are downloaded
- **Verify file paths**: Input image and audio must exist on the server
- **Review execution log**: Check the bottom panel for specific error messages

### WebSocket Connection Issues
- **Port 8188**: Ensure WebSocket port is not blocked
- **Browser console**: Check for WebSocket errors in browser dev tools
- **Server logs**: Check ComfyUI terminal output for errors

### Video Not Displaying
- **Check history endpoint**: Manually check `http://SERVER:8188/history/PROMPT_ID`
- **Verify output format**: Ensure video was generated (check `outputs.gifs` in history)
- **CORS headers**: Video viewing may fail if CORS is not properly configured

## API Reference

For complete ComfyUI API documentation, see:
- [`ComfyUI_API_Documentation.md`](./ComfyUI_API_Documentation.md)
- Official docs: https://docs.comfy.org/

## Architecture

### Technology Stack
- **Frontend**: Vanilla JavaScript (ES6+)
- **Styling**: Tailwind CSS (via CDN)
- **Communication**:
  - REST API for workflow submission
  - WebSocket API for real-time progress monitoring

### Key Components

1. **Connection Manager**: Handles server connectivity and status
2. **Workflow Engine**: Loads and modifies workflow JSON
3. **WebSocket Handler**: Monitors execution progress
4. **Results Manager**: Retrieves and displays generated videos

### Data Flow

```
User Input → Form Validation → Workflow Modification
    ↓
Submit to ComfyUI (/prompt endpoint)
    ↓
WebSocket Connection (progress updates)
    ↓
Retrieve Results (/history endpoint)
    ↓
Display Video (/view endpoint)
```

## Known Limitations

1. **File Upload**: This version requires files to already exist on the ComfyUI server
2. **Single Workflow**: Only supports the InfiniteTalk workflow
3. **No Queue Management**: Cannot view or manage the ComfyUI queue
4. **No History Browser**: Only shows the current generation result

## Future Enhancements

- [ ] File upload functionality
- [ ] Multiple workflow support
- [ ] Queue management interface
- [ ] History browser with thumbnails
- [ ] Batch processing
- [ ] Parameter presets/templates
- [ ] Real-time preview images during generation

## License

This webapp example is provided as-is for educational and demonstration purposes.

## Support

For issues related to:
- **ComfyUI**: https://github.com/comfyanonymous/ComfyUI
- **InfiniteTalk**: Check the original model repository
- **This webapp**: Create an issue in this repository
