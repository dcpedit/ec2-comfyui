# ComfyUI API Documentation

## Table of Contents
- [Overview](#overview)
- [Server Configuration](#server-configuration)
- [API Endpoints](#api-endpoints)
- [Workflow/Prompt Structure](#workflowprompt-structure)
- [WebSocket API](#websocket-api)
- [Usage Examples](#usage-examples)
- [Node Types Reference](#node-types-reference)
- [Best Practices](#best-practices)

---

## Overview

ComfyUI provides a RESTful HTTP API and WebSocket API for programmatic interaction with the image generation system. The API allows you to:

- Submit workflows (prompts) for execution
- Monitor execution progress in real-time
- Retrieve generated images and execution history
- Stream images directly via WebSocket

**Base URL**: `http://127.0.0.1:8188` (default)

---

## Server Configuration

### Default Settings
- **Host**: `127.0.0.1`
- **Port**: `8188`
- **Protocol**: HTTP for REST endpoints, WebSocket for real-time communication

### Client ID
A unique client identifier (UUID) is recommended for WebSocket connections to track execution status:

```python
import uuid
client_id = str(uuid.uuid4())
```

---

## API Endpoints

### 1. POST `/prompt`

Submit a workflow for execution.

#### Request Format

**Headers**:
- `Content-Type: application/json`

**Body**:
```json
{
  "prompt": {
    // Workflow definition (see Workflow Structure section)
  },
  "client_id": "optional-client-uuid",
  "prompt_id": "optional-prompt-uuid",
  "extra_data": {
    "api_key_comfy_org": "your-api-key"  // Optional: for Comfy API nodes
  }
}
```

#### Parameters

| Parameter | Type | Required | Description |
|-----------|------|----------|-------------|
| `prompt` | Object | Yes | Workflow definition with nodes and connections |
| `client_id` | String | No | UUID for tracking execution via WebSocket |
| `prompt_id` | String | No | Custom UUID for prompt identification |
| `extra_data` | Object | No | Additional data (e.g., API keys for Comfy.org nodes) |

#### Response

```json
{
  "prompt_id": "generated-or-provided-uuid",
  "number": 123,
  "node_errors": {}
}
```

#### Example (Python)

```python
import json
import urllib.request

def queue_prompt(prompt):
    p = {"prompt": prompt}
    data = json.dumps(p).encode('utf-8')
    req = urllib.request.Request("http://127.0.0.1:8188/prompt", data=data)
    response = urllib.request.urlopen(req)
    return json.loads(response.read())
```

---

### 2. GET `/history/{prompt_id}`

Retrieve execution history and outputs for a specific prompt.

#### Request Format

```
GET http://127.0.0.1:8188/history/{prompt_id}
```

#### Response

```json
{
  "prompt_id": {
    "prompt": [...],
    "outputs": {
      "node_id": {
        "images": [
          {
            "filename": "ComfyUI_00001_.png",
            "subfolder": "",
            "type": "output"
          }
        ]
      }
    },
    "status": {
      "status_str": "success",
      "completed": true,
      "messages": []
    }
  }
}
```

#### Example (Python)

```python
import urllib.request
import json

def get_history(prompt_id):
    url = f"http://127.0.0.1:8188/history/{prompt_id}"
    with urllib.request.urlopen(url) as response:
        return json.loads(response.read())
```

---

### 3. GET `/view`

Retrieve a generated image file.

#### Request Format

```
GET http://127.0.0.1:8188/view?filename={filename}&subfolder={subfolder}&type={type}
```

#### Query Parameters

| Parameter | Type | Required | Description |
|-----------|------|----------|-------------|
| `filename` | String | Yes | Image filename from history output |
| `subfolder` | String | No | Subfolder path (can be empty) |
| `type` | String | Yes | File type (e.g., "output", "input", "temp") |

#### Response

Binary image data (PNG/JPEG/etc.)

#### Example (Python)

```python
import urllib.request
import urllib.parse

def get_image(filename, subfolder, folder_type):
    data = {"filename": filename, "subfolder": subfolder, "type": folder_type}
    url_values = urllib.parse.urlencode(data)
    url = f"http://127.0.0.1:8188/view?{url_values}"
    with urllib.request.urlopen(url) as response:
        return response.read()
```

---

## Workflow/Prompt Structure

A workflow (prompt) is a JSON object where each key is a unique node ID, and the value defines the node's type and inputs.

### Basic Structure

```json
{
  "node_id": {
    "class_type": "NodeClassName",
    "inputs": {
      "parameter_name": "value",
      "connected_input": ["source_node_id", output_index]
    }
  }
}
```

### Node Connection Format

Inputs can be:
1. **Direct values**: `"seed": 12345`
2. **Node connections**: `["source_node_id", output_index]`

Output index indicates which output from the source node to use (starts at 0).

### Complete Workflow Example

```json
{
  "3": {
    "class_type": "KSampler",
    "inputs": {
      "seed": 8566257,
      "steps": 20,
      "cfg": 8,
      "sampler_name": "euler",
      "scheduler": "normal",
      "denoise": 1,
      "model": ["4", 0],
      "positive": ["6", 0],
      "negative": ["7", 0],
      "latent_image": ["5", 0]
    }
  },
  "4": {
    "class_type": "CheckpointLoaderSimple",
    "inputs": {
      "ckpt_name": "v1-5-pruned-emaonly.safetensors"
    }
  },
  "5": {
    "class_type": "EmptyLatentImage",
    "inputs": {
      "width": 512,
      "height": 512,
      "batch_size": 1
    }
  },
  "6": {
    "class_type": "CLIPTextEncode",
    "inputs": {
      "text": "masterpiece best quality girl",
      "clip": ["4", 1]
    }
  },
  "7": {
    "class_type": "CLIPTextEncode",
    "inputs": {
      "text": "bad hands",
      "clip": ["4", 1]
    }
  },
  "8": {
    "class_type": "VAEDecode",
    "inputs": {
      "samples": ["3", 0],
      "vae": ["4", 2]
    }
  },
  "9": {
    "class_type": "SaveImage",
    "inputs": {
      "filename_prefix": "ComfyUI",
      "images": ["8", 0]
    }
  }
}
```

### Exporting Workflows

You can export any workflow from the ComfyUI web interface:
- Navigate to **File → Export (API)** to get the API-formatted JSON

---

### 4. POST `/upload/image`

Upload image or audio files to the ComfyUI server's input directory.

#### Request Format

**Method**: `POST`

**Headers**:
- `Content-Type: multipart/form-data`

**Body Parameters**:

| Parameter | Type | Required | Description |
|-----------|------|----------|-------------|
| `image` | File | Yes | The file to upload (images or audio files) |
| `overwrite` | Boolean | No | If `true`, overwrites existing files with the same name (default: `false`) |
| `subfolder` | String | No | Subdirectory within the input folder |
| `type` | String | No | Destination folder: `input` (default), `output`, or `temp` |

#### Response

```json
{
  "name": "uploaded_filename.png",
  "subfolder": "",
  "type": "input"
}
```

#### Example (Python)

```python
import requests
import os

server_address = "127.0.0.1:8188"
api_endpoint = f"http://{server_address}/upload/image"

image_path = "path/to/your/image.png"

if os.path.exists(image_path):
    with open(image_path, "rb") as image_file:
        files = {"image": (os.path.basename(image_path), image_file, "image/png")}
        data = {"overwrite": "true"}

        response = requests.post(api_endpoint, files=files, data=data)
        response.raise_for_status()

        result = response.json()
        print(f"Uploaded: {result['name']}")
```

#### Example (JavaScript/Fetch)

```javascript
async function uploadImage(file) {
    const formData = new FormData();
    formData.append('image', file);
    formData.append('overwrite', 'true');

    const response = await fetch('http://127.0.0.1:8188/upload/image', {
        method: 'POST',
        body: formData
    });

    const result = await response.json();
    console.log('Uploaded:', result.name);
    return result.name;
}
```

#### Using Uploaded Files in Workflows

After uploading a file, it will be available in the ComfyUI `input/` directory. To use it in a workflow:

1. Upload the file using the `/upload/image` endpoint
2. Note the returned filename from the response
3. In your workflow JSON, reference the file in the appropriate node:

```json
{
  "284": {
    "class_type": "LoadImage",
    "inputs": {
      "image": "uploaded_filename.png"
    }
  }
}
```

#### Notes

- Despite the endpoint name, `/upload/image` accepts any file type including audio files
- Uploaded files are stored in `ComfyUI/input/` by default
- The server must be started with `--listen 0.0.0.0` to accept uploads from remote clients
- For CORS support (web browsers), add `--enable-cors-header` when starting ComfyUI

---

## WebSocket API

The WebSocket API provides real-time updates on workflow execution progress.

### Connection

```python
import websocket

server_address = "127.0.0.1:8188"
client_id = str(uuid.uuid4())

ws = websocket.WebSocket()
ws.connect(f"ws://{server_address}/ws?clientId={client_id}")
```

**Connection URL**: `ws://127.0.0.1:8188/ws?clientId={client_id}`

### Message Types

#### 1. Text Messages (JSON)

Status updates are sent as JSON strings:

```json
{
  "type": "executing",
  "data": {
    "node": "3",
    "prompt_id": "uuid-here"
  }
}
```

**Message Types**:
- `executing`: Indicates which node is currently executing
  - `data.node`: Current node ID (or `null` when execution completes)
  - `data.prompt_id`: The prompt being executed

#### 2. Binary Messages

Binary data contains image previews or streamed results:
- **Latent previews**: During generation, preview images are sent as binary data
- **SaveImageWebsocket**: Full images streamed directly (skip disk save)

**Format**: First 8 bytes are metadata, image data starts at byte 8
```python
image_data = binary_message[8:]
```

### Monitoring Execution

```python
def wait_for_completion(ws, prompt_id):
    while True:
        message = ws.recv()

        if isinstance(message, str):
            data = json.loads(message)
            if data['type'] == 'executing':
                if data['data']['node'] is None and data['data']['prompt_id'] == prompt_id:
                    break  # Execution complete
        else:
            # Binary data (preview images)
            pass
```

### Receiving Images via WebSocket

Use the `SaveImageWebsocket` node to stream images directly:

```python
def get_images_via_websocket(ws, prompt, target_node_id):
    prompt_id = queue_prompt(prompt)['prompt_id']
    output_images = {}
    current_node = ""

    while True:
        out = ws.recv()
        if isinstance(out, str):
            message = json.loads(out)
            if message['type'] == 'executing':
                data = message['data']
                if data['prompt_id'] == prompt_id:
                    if data['node'] is None:
                        break
                    else:
                        current_node = data['node']
        else:
            # Binary image data
            if current_node == target_node_id:
                images = output_images.get(current_node, [])
                images.append(out[8:])  # Skip first 8 bytes
                output_images[current_node] = images

    return output_images
```

---

## Usage Examples

### Example 1: Basic Prompt Submission

```python
import json
import urllib.request

# Load and modify workflow
prompt = json.loads(open("workflow.json").read())

# Customize parameters
prompt["6"]["inputs"]["text"] = "masterpiece best quality landscape"
prompt["3"]["inputs"]["seed"] = 42

# Submit
p = {"prompt": prompt}
data = json.dumps(p).encode('utf-8')
req = urllib.request.Request("http://127.0.0.1:8188/prompt", data=data)
urllib.request.urlopen(req)
```

### Example 2: Queue and Wait for Completion

```python
import websocket
import uuid
import json

client_id = str(uuid.uuid4())
prompt_id = str(uuid.uuid4())

# Connect WebSocket
ws = websocket.WebSocket()
ws.connect(f"ws://127.0.0.1:8188/ws?clientId={client_id}")

# Queue prompt
p = {"prompt": prompt, "client_id": client_id, "prompt_id": prompt_id}
data = json.dumps(p).encode('utf-8')
req = urllib.request.Request("http://127.0.0.1:8188/prompt", data=data)
urllib.request.urlopen(req)

# Wait for completion
while True:
    message = json.loads(ws.recv())
    if message['type'] == 'executing':
        if message['data']['node'] is None and message['data']['prompt_id'] == prompt_id:
            break

ws.close()
```

### Example 3: Retrieve Generated Images

```python
import urllib.request
import json

# Get history
def get_history(prompt_id):
    url = f"http://127.0.0.1:8188/history/{prompt_id}"
    with urllib.request.urlopen(url) as response:
        return json.loads(response.read())

# Download images
def get_image(filename, subfolder, folder_type):
    import urllib.parse
    data = {"filename": filename, "subfolder": subfolder, "type": folder_type}
    url_values = urllib.parse.urlencode(data)
    url = f"http://127.0.0.1:8188/view?{url_values}"
    with urllib.request.urlopen(url) as response:
        return response.read()

# Usage
history = get_history(prompt_id)[prompt_id]
for node_id in history['outputs']:
    node_output = history['outputs'][node_id]
    if 'images' in node_output:
        for image in node_output['images']:
            image_data = get_image(
                image['filename'],
                image['subfolder'],
                image['type']
            )
            # Save or process image_data
            with open(f"output_{image['filename']}", 'wb') as f:
                f.write(image_data)
```

### Example 4: Stream Images with SaveImageWebsocket

```python
# Replace SaveImage node with SaveImageWebsocket in workflow
workflow["save_node"] = {
    "class_type": "SaveImageWebsocket",
    "inputs": {
        "images": ["8", 0]  # Connect to VAEDecode output
    }
}

# Connect and receive
ws = websocket.WebSocket()
ws.connect(f"ws://127.0.0.1:8188/ws?clientId={client_id}")

prompt_id = queue_prompt(workflow)['prompt_id']
images = []
current_node = ""

while True:
    out = ws.recv()
    if isinstance(out, str):
        message = json.loads(out)
        if message['type'] == 'executing':
            if message['data']['node'] is None:
                break
            current_node = message['data']['node']
    else:
        if current_node == 'save_node':
            images.append(out[8:])

ws.close()

# Convert to PIL Image
from PIL import Image
import io
for img_data in images:
    image = Image.open(io.BytesIO(img_data))
    image.show()
```

---

## Node Types Reference

### Common Node Classes

#### CheckpointLoaderSimple
Loads a model checkpoint file.

```json
{
  "class_type": "CheckpointLoaderSimple",
  "inputs": {
    "ckpt_name": "model_name.safetensors"
  }
}
```

**Outputs**:
- [0]: MODEL
- [1]: CLIP
- [2]: VAE

---

#### CLIPTextEncode
Encodes text prompts using CLIP.

```json
{
  "class_type": "CLIPTextEncode",
  "inputs": {
    "text": "your prompt here",
    "clip": ["checkpoint_node_id", 1]
  }
}
```

**Outputs**:
- [0]: CONDITIONING

---

#### EmptyLatentImage
Creates an empty latent image tensor.

```json
{
  "class_type": "EmptyLatentImage",
  "inputs": {
    "width": 512,
    "height": 512,
    "batch_size": 1
  }
}
```

**Outputs**:
- [0]: LATENT

---

#### KSampler
Performs sampling/generation.

```json
{
  "class_type": "KSampler",
  "inputs": {
    "seed": 123456,
    "steps": 20,
    "cfg": 8,
    "sampler_name": "euler",
    "scheduler": "normal",
    "denoise": 1.0,
    "model": ["model_node_id", 0],
    "positive": ["positive_prompt_node_id", 0],
    "negative": ["negative_prompt_node_id", 0],
    "latent_image": ["latent_node_id", 0]
  }
}
```

**Common Sampler Names**:
- `euler`, `euler_ancestral`
- `heun`, `dpm_2`, `dpm_2_ancestral`
- `lms`, `dpm_fast`, `dpm_adaptive`
- `dpmpp_2s_ancestral`, `dpmpp_2m`, `dpmpp_sde`
- `ddim`, `uni_pc`

**Schedulers**:
- `normal`, `karras`, `exponential`, `sgm_uniform`, `simple`, `ddim_uniform`

**Outputs**:
- [0]: LATENT

---

#### VAEDecode
Decodes latent to image.

```json
{
  "class_type": "VAEDecode",
  "inputs": {
    "samples": ["sampler_node_id", 0],
    "vae": ["checkpoint_node_id", 2]
  }
}
```

**Outputs**:
- [0]: IMAGE

---

#### SaveImage
Saves image to disk.

```json
{
  "class_type": "SaveImage",
  "inputs": {
    "filename_prefix": "ComfyUI",
    "images": ["vae_decode_node_id", 0]
  }
}
```

**Outputs**:
- Saved to output folder
- Referenced in history endpoint

---

#### SaveImageWebsocket
Streams image via WebSocket (no disk save).

```json
{
  "class_type": "SaveImageWebsocket",
  "inputs": {
    "images": ["vae_decode_node_id", 0]
  }
}
```

**Outputs**:
- Binary data sent via WebSocket connection

---

## Best Practices

### 1. Connection Management

Always close WebSocket connections when done:
```python
ws.close()
```

This prevents connection timeout issues in long-running applications (e.g., Gradio apps).

### 2. Unique Identifiers

Use UUIDs for client_id and prompt_id:
```python
import uuid
client_id = str(uuid.uuid4())
prompt_id = str(uuid.uuid4())
```

### 3. Error Handling

Always handle potential errors:
```python
try:
    response = urllib.request.urlopen(req)
    result = json.loads(response.read())
    if result.get('node_errors'):
        print(f"Node errors: {result['node_errors']}")
except urllib.error.HTTPError as e:
    print(f"HTTP Error: {e.code} - {e.reason}")
except Exception as e:
    print(f"Error: {e}")
```

### 4. API Key Security

For Comfy.org API nodes, use environment variables:
```python
import os

extra_data = {
    "api_key_comfy_org": os.environ.get("COMFY_API_KEY")
}
```

Generate keys at: https://platform.comfy.org/login

### 5. Workflow Export

Use the GUI to generate API format:
1. Create workflow in ComfyUI web interface
2. Go to **File → Export (API)**
3. Use exported JSON as template

### 6. Batch Processing

For multiple generations, reuse WebSocket connection:
```python
ws = websocket.WebSocket()
ws.connect(f"ws://{server_address}/ws?clientId={client_id}")

for prompt in prompts:
    images = get_images(ws, prompt)
    process_images(images)

ws.close()
```

### 7. Image Previews

Handle binary preview data during generation:
```python
from io import BytesIO
from PIL import Image

if isinstance(message, bytes):
    preview_image = Image.open(BytesIO(message[8:]))
    # Store or display preview
```

### 8. Timeout Configuration

Set appropriate timeouts for long-running generations:
```python
import socket
socket.setdefaulttimeout(600)  # 10 minutes
```

---

## Troubleshooting

### Common Issues

**Connection Refused**
- Verify ComfyUI server is running
- Check host/port configuration
- Ensure firewall allows connections

**Node Errors in Response**
- Validate workflow JSON structure
- Check node connections (source node IDs and output indices)
- Verify model files exist (checkpoint paths)

**WebSocket Timeout**
- Close connections properly with `ws.close()`
- Check server logs for errors
- Increase timeout settings

**Missing Images in History**
- Ensure workflow includes output nodes (SaveImage)
- Verify execution completed successfully
- Check output directory permissions

---

## Additional Resources

- **Official Documentation**: https://docs.comfy.org/
- **API Nodes Tutorial**: https://docs.comfy.org/tutorials/api-nodes/overview
- **WebSocket Client Library**: https://github.com/websocket-client/websocket-client
- **ComfyUI Platform**: https://platform.comfy.org/

---

## Version Information

This documentation is based on the example scripts provided in ComfyUI's `script_examples/` directory:
- `basic_api_example.py`
- `websockets_api_example.py`
- `websockets_api_example_ws_images.py`

For the most up-to-date API information, refer to the official ComfyUI repository and documentation.
