"""Forge worker HTTP layer — exposes the RunPod-shaped job API on any host.

Mirrors the api.runpod.ai/v2 serverless surface that ForgeHub already speaks:

    POST /run            {"input": {...}}  -> {"id", "status"}
    GET  /status/{id}                      -> {status, output, delayTime, executionTime, error?}
    POST /cancel/{id}                      -> {"status": "CANCELLED"}
    GET  /healthz                          -> {"ok", "comfy", "jobs"}

The ComfyUI worker handler (/opt/serverless/handler.py, copied in by the
worker Dockerfile) is driven exactly like the runpod job loop would: each
POST /run spawns an asyncio task that awaits handler(job) and the result is
handed back through /status. runpod.serverless.progress_update is captured
into the job's `output` field while IN_PROGRESS — same place RunPod puts it,
so progress + live previews reach ForgeHub unchanged.
"""

import asyncio
import os
import sys
import threading
import time
import uuid

sys.path.insert(0, "/opt/serverless")

import runpod.serverless  # noqa: E402

_JOBS: dict[str, dict] = {}
_MAX_JOBS = 200


def _capture_progress(job, payload):
    entry = _JOBS.get(job.get("id") or "")
    if entry is not None:
        entry["progress"] = payload


# No RunPod job context exists on this host — route progress updates into the
# in-memory job table instead (must happen before handler.py binds the name).
runpod.serverless.progress_update = _capture_progress

import handler  # noqa: E402

from fastapi import Depends, FastAPI, HTTPException, Request  # noqa: E402

# Mirrors the `if __name__ == "__main__"` block in handler.py — importing the
# module alone does not boot ComfyUI.
threading.Thread(target=handler._boot_in_bg, daemon=True).start()

app = FastAPI(title="forge-modal-worker")

_FORGE_TOKEN = os.environ.get("FORGE_TOKEN", "")


def _auth(request: Request):
    if _FORGE_TOKEN and request.headers.get("authorization") != f"Bearer {_FORGE_TOKEN}":
        raise HTTPException(status_code=401, detail="unauthorized")


async def _run_job(job_id: str, job: dict) -> None:
    entry = _JOBS[job_id]
    entry["status"] = "IN_PROGRESS"
    entry["started"] = time.time()
    try:
        out = await handler.handler(job)
        entry.update(status="COMPLETED", output=out, finished=time.time())
    except asyncio.CancelledError:
        entry.update(status="CANCELLED", finished=time.time())
    except Exception as exc:
        entry.update(status="FAILED", error=str(exc), finished=time.time())


def _prune_jobs() -> None:
    done = [k for k, v in _JOBS.items() if v["status"] in ("COMPLETED", "FAILED", "CANCELLED")]
    while len(_JOBS) > _MAX_JOBS and done:
        _JOBS.pop(done.pop(0), None)


@app.post("/run", dependencies=[Depends(_auth)])
async def run(request: Request):
    body = await request.json()
    job_id = uuid.uuid4().hex
    job: dict = {"id": job_id, "input": body.get("input") or {}}
    if body.get("s3Config"):
        job["s3Config"] = body["s3Config"]
    _prune_jobs()
    _JOBS[job_id] = {"status": "IN_QUEUE", "created": time.time()}
    _JOBS[job_id]["task"] = asyncio.create_task(_run_job(job_id, job))
    return {"id": job_id, "status": "IN_QUEUE"}


@app.get("/status/{job_id}", dependencies=[Depends(_auth)])
async def status(job_id: str):
    entry = _JOBS.get(job_id)
    if entry is None:
        raise HTTPException(status_code=404, detail="unknown job")
    now = time.time()
    started = entry.get("started")
    finished = entry.get("finished")
    resp = {
        "id": job_id,
        "status": entry["status"],
        "delayTime": int(((started or now) - entry["created"]) * 1000),
        "executionTime": int(((finished or now) - (started or entry["created"])) * 1000),
    }
    if entry["status"] == "COMPLETED":
        resp["output"] = entry.get("output")
    elif entry.get("progress") is not None:
        resp["output"] = entry["progress"]
    if entry.get("error"):
        resp["error"] = entry["error"]
    return resp


@app.post("/cancel/{job_id}", dependencies=[Depends(_auth)])
async def cancel(job_id: str):
    entry = _JOBS.get(job_id)
    if entry is None:
        raise HTTPException(status_code=404, detail="unknown job")
    task = entry.get("task")
    if task is not None and not task.done():
        task.cancel()
    else:
        entry["status"] = "CANCELLED"
    return {"id": job_id, "status": "CANCELLED"}


@app.get("/healthz")
async def healthz():
    return {
        "ok": True,
        "comfy": handler._BOOT_DONE.is_set(),
        "comfy_err": str(handler._BOOT_ERR) if handler._BOOT_ERR else None,
        "jobs": len(_JOBS),
    }


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(app, host="0.0.0.0", port=int(os.environ.get("WORKER_PORT", "8189")), log_level="info")
