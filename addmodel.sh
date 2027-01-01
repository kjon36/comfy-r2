#!/usr/bin/env bash
# Download one model file from Hugging Face once and store it permanently in Cloudflare R2.
# Usage: addmodel <name> <hf_repo> <file_in_repo> <comfyui_subfolder>
# Supports gated repos via HF_TOKEN env var automatically.
set -euo pipefail

[ -r /root/.emage_r2.env ] && . /root/.emage_r2.env

NAME="${1:?usage: addmodel <name> <hf_repo> <file_in_repo> <comfyui_subfolder>}"
REPO="${2:?missing hf_repo}"
FILE="${3:?missing file_in_repo}"
SUB="${4:?missing comfyui_subfolder}"

BUCKET="${R2_BUCKET:-${R2_BUCKET_NAME:-}}"
if [ -z "${BUCKET}" ]; then
  echo "!! ERROR: set R2_BUCKET (or R2_BUCKET_NAME) first." >&2
  exit 1
fi
ENDPOINT="${R2_ENDPOINT_URL:-}"
if [ -z "${ENDPOINT}" ] && [ -n "${R2_ACCOUNT_ID:-}" ]; then
  ENDPOINT="https://${R2_ACCOUNT_ID}.r2.cloudflarestorage.com"
fi
ENDPOINT="${ENDPOINT%/}"
WORKERS="${R2_WORKERS:-32}"

BASE="$(basename "${FILE}")"
DEST_RCLONE="r2:${BUCKET}/comfy-models/${NAME}/${SUB}/${BASE}"
if rclone lsf --s3-no-check-bucket "${DEST_RCLONE}" >/dev/null 2>&1; then
  echo ">>> already in R2: ${NAME}/${SUB}/${BASE}"
  exit 0
fi

TMP_DIR="/tmp/addmodel_$$"
mkdir -p "${TMP_DIR}"
trap 'rm -rf "${TMP_DIR}"' EXIT

echo ">>> downloading ${BASE} from ${REPO} ..."
if command -v hf >/dev/null 2>&1; then
  hf download "${REPO}" "${FILE}" --local-dir "${TMP_DIR}"
else
  huggingface-cli download "${REPO}" "${FILE}" --local-dir "${TMP_DIR}"
fi

echo ">>> uploading to ${DEST_RCLONE} ..."
if command -v s5cmd >/dev/null 2>&1 && [ -n "${ENDPOINT}" ] && [ -n "${AWS_ACCESS_KEY_ID:-}" ]; then
  s5cmd --numworkers "${WORKERS}" --endpoint-url "${ENDPOINT}" \
    cp "${TMP_DIR}/${FILE}" "s3://${BUCKET}/comfy-models/${NAME}/${SUB}/${BASE}"
else
  rclone copyto "${TMP_DIR}/${FILE}" "${DEST_RCLONE}" \
    --s3-no-check-bucket --transfers 8 --progress
fi
echo ">>> done. On any pod: getmodel ${NAME}"
