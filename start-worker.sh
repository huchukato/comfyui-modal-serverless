#!/bin/bash
# Modal worker entrypoint — mirrors the worker image's serverless-entrypoint.sh
# (ComfyUI materialize + volume populate in a background subshell) but execs
# worker_server.py instead of the runpod job loop.
set -e

export PATH="/workspace/runpod-slim/ComfyUI/.venv-${VENV_SUFFIX:-cu130}/bin:$PATH"

PREP_DONE="${PREP_DONE:-/tmp/comfy-prep.done}"
rm -f "$PREP_DONE"

# ComfyUI lives on the mounted volume so node packs survive container restarts
# (the image's /workspace is empty — Modal Volumes only mount on empty paths,
# so the volume is at /runpod-volume and runpod-slim links into it).
mkdir -p /workspace "/runpod-volume/${FORGE_WORKDIR:-mmh3-worker}"
rm -rf /workspace/runpod-slim
ln -sfn "/runpod-volume/${FORGE_WORKDIR:-mmh3-worker}" /workspace/runpod-slim

# Models root: reuse the pod app's tree when it already exists on this volume
# (the interactive image downloads ~94GB under runpod-slim/ComfyUI/models),
# otherwise the worker's own models/ dir. populate-volume.sh fills any gaps.
MODELS_VOL="/runpod-volume"
if [ ! -d "$MODELS_VOL/models" ] && [ -d "$MODELS_VOL/runpod-slim/ComfyUI/models" ]; then
    MODELS_VOL="$MODELS_VOL/runpod-slim/ComfyUI"
fi
export VOL_ROOT="$MODELS_VOL"

(
    set -e
    trap 'touch "$PREP_DONE"' EXIT

    COMFYUI_DIR="/workspace/runpod-slim/ComfyUI"
    BAKED="/opt/comfyui-baked"

    if [ ! -f "$COMFYUI_DIR/main.py" ]; then
        echo "Materializing baked ComfyUI into workspace..."
        mkdir -p "$COMFYUI_DIR"
        cp -a "$BAKED/." "$COMFYUI_DIR/"
    fi

    for d in "$COMFYUI_DIR"/custom_nodes/*/; do
        printf 'node %s @ %s\n' "$(basename "$d")" "$(git -C "$d" rev-parse --short HEAD 2>/dev/null || echo n/a)"
    done

    # Modal's add_python shadows /usr/local/bin/python3.12 — build the ComfyUI
    # venv from the image's apt python so --system-site-packages sees the
    # baked torch/PIL in /usr/local/lib/python3.12/dist-packages.
    VENV_DIR="$COMFYUI_DIR/.venv-${VENV_SUFFIX:-cu130}"
    if [ ! -f "$VENV_DIR/bin/activate" ]; then
        rm -rf "$VENV_DIR"
        /usr/bin/python3.12 -m venv --system-site-packages "$VENV_DIR"
    fi

    cat > "$COMFYUI_DIR/extra_model_paths.yaml" << YAML
runpod_volume:
  base_path: $MODELS_VOL/models
  checkpoints: checkpoints
  diffusion_models: diffusion_models
  unet: unet
  loras: loras
  vae: vae
  text_encoders: text_encoders
  clip_projections: clip_projections
  LLM: LLM
  clip: clip
  clip_vision: clip_vision
  vae_approx: vae_approx
  ultralytics_bbox: ultralytics/bbox
  ultralytics_segm: ultralytics/segm
  sams: sams
  upscale_models: upscale_models
  background_removal: background_removal
  frame_interpolation: frame_interpolation
YAML

    if [ "${VOLUME_AUTOPOPULATE:-true}" = "true" ]; then
        /opt/serverless/populate-volume.sh || echo "worker: volume populate failed — jobs may error on missing models" >&2
    fi
) &

exec /usr/bin/python3.12 /opt/serverless/worker_server.py
