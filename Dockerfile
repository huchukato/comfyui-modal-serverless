# comfyui-modal-serverless — RunPod worker image + ForgeHub HTTP layer.
#
#   docker build --build-arg WORKER_IMAGE=<local worker image> -t huchukato/comfyui-modal-serverless:<family> .
#
# The base is a locally-built worker image (runpod-minimax-h3 / runpod-ltx-25 /
# runpod-qwen21 Dockerfile) — the same files RunPod Hub deploys, minus the
# runpod job loop: worker_server.py drives handler.py over HTTP instead.

ARG WORKER_IMAGE
FROM ${WORKER_IMAGE}

RUN pip install --no-cache-dir fastapi "uvicorn[standard]"

COPY worker_server.py start-worker.sh /opt/serverless/
COPY modal-entrypoint.sh /usr/local/bin/modal-entrypoint.sh
RUN chmod +x /opt/serverless/start-worker.sh /usr/local/bin/modal-entrypoint.sh

# The worker entrypoint execs the runpod loop — swap for a pass-through so
# Modal's runner actually starts (the function body launches start-worker.sh).
ENTRYPOINT ["/usr/local/bin/modal-entrypoint.sh"]
