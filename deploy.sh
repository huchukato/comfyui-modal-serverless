#!/usr/bin/env bash
# Deploy Forge ComfyUI workers to Modal — one app per model family.
#   ./deploy.sh            all families (mmh3 ltx25 qwen21)
#   ./deploy.sh mmh3       one family
# Env: FORGE_TOKEN (optional — Bearer auth on /run /status /cancel),
#      FORGE_VOLUME, FORGE_GPU, FORGE_MIN_CONTAINERS — see modal_app.py.
set -euo pipefail
cd "$(dirname "$0")"

command -v modal >/dev/null 2>&1 || { echo "modal CLI not found — pip install modal" >&2; exit 1; }
modal profile current >/dev/null 2>&1 || { echo "Not authenticated — run: modal token new" >&2; exit 1; }

FAMS=("$@"); [ ${#FAMS[@]} -eq 0 ] && FAMS=(mmh3 ltx25 qwen21)
for fam in "${FAMS[@]}"; do
  case "$fam" in mmh3|ltx25|qwen21) ;; *) echo "unknown family: $fam" >&2; exit 1;; esac
  echo "==> deploy comfyui-$fam-worker (image :$fam)"
  FORGE_APP="comfyui-$fam-worker" \
  FORGE_IMAGE="huchukato/comfyui-modal-serverless:$fam" \
    modal deploy modal_app.py
done

echo
echo "Paste these in ForgeHub → Settings → Modal:"
for fam in "${FAMS[@]}"; do
  echo "  ${fam^^} · https://$(modal profile current)--comfyui-$fam-worker-api.us-east.modal.run"
done
