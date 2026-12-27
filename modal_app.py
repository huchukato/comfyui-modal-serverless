"""ComfyUI Modal worker — the Forge worker image as a serverless HTTP endpoint.

Deploy:  modal deploy modal_app.py
Env:     FORGE_IMAGE (default huchukato/comfyui-modal-serverless:mmh3)
         FORGE_GPU (default L40S) · FORGE_VOLUME · FORGE_WORKDIR
         FORGE_MIN_CONTAINERS (default 0 — set 1 for always-warm)
         FORGE_SCALEDOWN_S (default 600)
         FORGE_TOKEN — when set, /run|/status|/cancel require Bearer auth
         HF_TOKEN (gated model downloads on first boot)

The endpoint mirrors api.runpod.ai/v2 serverless calls — ForgeHub points at
the printed URL and speaks the same /run + /status protocol.
"""

import os
import subprocess

import modal

IMAGE_REF = os.environ.get("FORGE_IMAGE", "huchukato/comfyui-modal-serverless:mmh3")
GPU = os.environ.get("FORGE_GPU", "L40S")
VOLUME_NAME = os.environ.get("FORGE_VOLUME", "comfyui-forge-workspace")
APP_NAME = os.environ.get("FORGE_APP", "comfyui-modal-worker")

app = modal.App(APP_NAME)

image = modal.Image.from_registry(IMAGE_REF, add_python="3.12")
workspace = modal.Volume.from_name(VOLUME_NAME, create_if_missing=True)
secrets = [modal.Secret.from_dict({"FORGE_TOKEN": os.environ["FORGE_TOKEN"]})] if os.environ.get("FORGE_TOKEN") else []


@app.function(
    image=image,
    gpu=GPU,
    volumes={"/runpod-volume": workspace},
    timeout=8 * 60 * 60,
    max_containers=1,
    secrets=secrets,
    min_containers=int(os.environ.get("FORGE_MIN_CONTAINERS", "0")),
    scaledown_window=int(os.environ.get("FORGE_SCALEDOWN_S", "600")),
)
@modal.concurrent(max_inputs=16)
@modal.web_server(8189, startup_timeout=300)
def api():
    subprocess.Popen(["bash", "/opt/serverless/start-worker.sh"])
