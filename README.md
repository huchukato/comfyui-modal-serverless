# ComfyUI Modal Serverless

![Modal OneClick — ComfyUI Workers](img/banner.jpg)

[![Platform](https://img.shields.io/badge/platform-macOS%20%7C%20Windows%20%7C%20Linux-blue)](#deploy)
[![Modal](https://img.shields.io/badge/Modal-Serverless%20GPU-7c5cff)](https://modal.com)
[![GPU](https://img.shields.io/badge/GPU-L40S%2048GB-009688)](#deploy)
[![Images](https://img.shields.io/badge/images-mmh3%20%C2%B7%20ltx25%20%C2%B7%20qwen21-7c5cff)](#deploy)
[![Discord](https://img.shields.io/discord/1578889783093231737?style=for-the-badge&logo=discord&logoColor=white&label=Discord&color=7c5cff)](https://discord.gg/kFJ26Hvazm) [![Ko-fi](https://img.shields.io/badge/Ko--fi-Support%20me-7c5cff?style=for-the-badge&logo=ko-fi&logoColor=white)](https://ko-fi.com/S6S21U9QDE)

The Forge worker images ([runpod-minimax-h3](https://github.com/huchukato/runpod-minimax-h3),
[runpod-ltx-25](https://github.com/huchukato/runpod-ltx-25),
[runpod-qwen21](https://github.com/huchukato/runpod-qwen21)) served on
[Modal](https://modal.com) — same ComfyUI, same API workflows, same
`handler.py`, but driven over HTTP instead of the RunPod job loop.

Each user deploys **their own** app on **their own** Modal account: GPU time
is billed to them (Modal's free credit covers a decent amount of testing),
and [ForgeHub](https://github.com/huchukato/ForgeHub) talks to the deployed
URL with the exact protocol it already uses for RunPod serverless endpoints.

## Run it from ForgeHub

[![Download ForgeHub](https://raw.githubusercontent.com/huchukato/runpod-minimax-h3/main/media/forgehub-release.jpeg)](https://github.com/huchukato/ForgeHub/releases/latest)

Download the app, then come back here to deploy your worker — you'll paste its
URL in **Settings → Modal**, flip the provider switch to **Modal**, launch a
recipe.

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
- `modal_app.py` is the deployable Modal app (`@modal.web_server` on the API).

## Deploy

```bash
pip install modal && modal token new   # one-time: opens the browser for login
./deploy.sh          # deploys all three families (mmh3 · ltx25 · qwen21)
./deploy.sh mmh3     # or just one — deploy.bat does the same on Windows
```

Each family becomes its own Modal app (`comfyui-<family>-worker`) on your own
account, and the script prints the URLs to paste into
**ForgeHub → Settings → Modal** (`https://<you>--comfyui-<family>-worker-api.<region>.modal.run`).
Leave a field empty for families you don't deploy.

First boot is long (model download onto the auto-created volume). `GET /healthz`
reports `comfy: true` when the worker is ready to take jobs.

Manual equivalent:

```bash
FORGE_APP=comfyui-mmh3-worker \
FORGE_IMAGE=huchukato/comfyui-modal-serverless:mmh3 \
  modal deploy modal_app.py
```

Env knobs: `FORGE_IMAGE` (worker family tag: `mmh3` · `ltx25` · `qwen21`),
`FORGE_GPU` (default `L40S`), `FORGE_VOLUME`, `FORGE_APP`,
`FORGE_MIN_CONTAINERS` (1 = always warm), `FORGE_SCALEDOWN_S` (default 600),
`HF_TOKEN` (gated downloads), `FORGE_TOKEN` (Bearer auth on `/run`,
`/status`, `/cancel` — `/healthz` stays open; `deploy.sh` inherits it — set
it before deploying and paste the same value in ForgeHub → Settings → Modal
→ Auth token), `VOLUME_AUTOPOPULATE=false` (skip model sync).

## Images

Prebuilt and published on Docker Hub as
`huchukato/comfyui-modal-serverless:{mmh3,ltx25,qwen21}` — deploy just pulls
them, nothing to build.
