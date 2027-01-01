#!/usr/bin/env bash
# Pull model bundles from Cloudflare R2 into ComfyUI using s5cmd (32 workers) with rclone fallback.
# Uses bucket-scoped rclone lsf --s3-no-check-bucket (never account-wide rclone lsd r2:).
set -uo pipefail

[ -r /root/.emage_r2.env ] && . /root/.emage_r2.env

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
DEST="${COMFY_MODELS_DIR:-/app/ComfyUI/models}"
WORKERS="${R2_WORKERS:-32}"

if [ "${1:-}" = "--list" ] || [ -z "${1:-}" ]; then
  echo "Bundles in r2:${BUCKET}/comfy-models :"
  rclone lsf --dirs-only --s3-no-check-bucket "r2:${BUCKET}/comfy-models" 2>/dev/null \
    | sed 's#/$##;s/^/  - /' || echo "  (none yet)"
  if [ -z "${1:-}" ]; then
    echo
    echo "Usage: getmodel <name> [name2 ...]"
  fi
  exit 0
fi

mkdir -p "${DEST}"
for NAME in "$@"; do
  SRC_RCLONE="r2:${BUCKET}/comfy-models/${NAME}"
  if ! rclone lsf --s3-no-check-bucket "${SRC_RCLONE}" >/dev/null 2>&1; then
    echo "!! no bundle '${NAME}' — try: getmodel --list"
    continue
  fi
  echo ">>> loading '${NAME}' -> ${DEST} ..."
  if command -v s5cmd >/dev/null 2>&1 && [ -n "${ENDPOINT}" ] && [ -n "${AWS_ACCESS_KEY_ID:-}" ]; then
    s5cmd --numworkers "${WORKERS}" --endpoint-url "${ENDPOINT}" \
      sync "s3://${BUCKET}/comfy-models/${NAME}/*" "${DEST}/"
  else
    rclone copy "${SRC_RCLONE}" "${DEST}" \
      --s3-no-check-bucket --transfers 16 --checkers 32 --fast-list --progress
  fi
  echo ">>> '${NAME}' ready."
done
echo ">>> reload ComfyUI (:8188) and pick the model in your loader node."
