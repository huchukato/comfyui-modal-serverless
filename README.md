# ComfyUI Modal Serverless

The Forge worker images ([runpod-minimax-h3](https://github.com/huchukato/runpod-minimax-h3),
[runpod-ltx-25](https://github.com/huchukato/runpod-ltx-25),
[runpod-qwen21](https://github.com/huchukato/runpod-qwen21)) served on
[Modal](https://modal.com) — same ComfyUI, same API workflows, same
`handler.py`, but driven over HTTP instead of the RunPod job loop.

Each user deploys **their own** app on **their own** Modal account: GPU time
is billed to them (Modal's free credit covers a decent amount of testing),
and [ForgeHub](https://github.com/huchukato/ForgeHub) talks to the deployed
URL with the exact protocol it already uses for RunPod serverless endpoints.

## How it works

```
ForgeHub ── POST /run {input:{workflow,params,images,video}} ──▶ worker_server.py (FastAPI :8189)
         ◀─ GET /status/{id} · POST /cancel/{id} ──              │
                                                                 ▼
                                            handler.py (from the worker image)
                                                                 ▼
                                                 ComfyUI :8188 (internal)
```

- `worker_server.py` mirrors `api.runpod.ai/v2` endpoints: `POST /run`,
  `GET /status/{id}`, `POST /cancel/{id}`, `GET /healthz`. Progress updates
  and live previews flow through `/status` exactly like RunPod.
- `start-worker.sh` = the worker entrypoint minus the runpod loop: it
  materializes ComfyUI onto the Modal Volume, writes `extra_model_paths.yaml`,
  runs `populate-volume.sh` (models auto-download on first boot — ~94 GB for
  mmh3, resumable), then execs the HTTP layer.
- `Dockerfile` layers this on top of a **locally-built** worker image.
- `modal_app.py` is the deployable Modal app (`@modal.web_server` on the API).

## Deploy

```bash
pip install modal && modal setup
FORGE_IMAGE=huchukato/comfyui-modal-serverless:mmh3 modal deploy modal_app.py
# → https://<you>--comfyui-modal-worker-api.<region>.modal.run
```

First boot is long (model download). `GET /healthz` reports `comfy: true`
when the worker is ready to take jobs.

Env knobs: `FORGE_IMAGE` (worker family tag: `mmh3` · `ltx25` · `qwen21`),
`FORGE_GPU` (default `L40S`), `FORGE_VOLUME`, `FORGE_APP`,
`FORGE_MIN_CONTAINERS` (1 = always warm), `FORGE_SCALEDOWN_S` (default 600),
`HF_TOKEN` (gated downloads), `VOLUME_AUTOPOPULATE=false` (skip model sync).

## Build the image

Done by `one_script_to_build_them_all.sh` in
[ComfyUI-Garage](https://github.com/huchukato/ComfyUI-Garage): it builds the
worker repo's Dockerfile locally and layers this repo's files on top:

```bash
./one_script_to_build_them_all.sh sl-mmh3   # → huchukato/comfyui-modal-serverless:mmh3
```

Manually:

```bash
docker build -t sl-base-mmh3 ../runpod-minimax-h3
docker build --build-arg WORKER_IMAGE=sl-base-mmh3 \
    -t huchukato/comfyui-modal-serverless:mmh3 --push .
```
