#!/usr/bin/env bash
# Episode Studio - cloud upscaler, one command:
#   bash run.sh [IN_DIR] [OUT_DIR]
# Defaults: /workspace/in -> /workspace/out (RunPod, Vast.ai and most GPU clouds use /workspace).
# On RunPod the Pod stops itself when all episodes are done (add --keep-running to prevent that).
set -e
IN="${1:-/workspace/in}"
OUT="${2:-/workspace/out}"
cd "$(dirname "$0")"
if ! command -v ffmpeg >/dev/null; then
  echo "Installing FFmpeg..."
  (apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ffmpeg) >/dev/null
fi
python3 -c "import torch" 2>/dev/null || { echo "Installing PyTorch..."; pip install -q torch; }
python3 -u upscale.py "$IN" "$OUT" --stop-when-done "${@:3}"
