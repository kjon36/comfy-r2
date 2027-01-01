#!/usr/bin/env bash
# Emage X comfy-r2 Container Entrypoint (Ampere / Ada / Blackwell CUDA 12.8)
# Supports both Guide 3 env names (R2_ACCESS_KEY / R2_SECRET_KEY / R2_ACCOUNT_ID / R2_BUCKET)
# and Emage X .env names (R2_ACCESS_KEY_ID / R2_SECRET_ACCESS_KEY / R2_ENDPOINT_URL / R2_BUCKET_NAME).
set -u

echo ">>> [1/5] SSH setup"
mkdir -p /root/.ssh /run/sshd
ssh-keygen -A >/dev/null 2>&1 || true
if [ -n "${PUBLIC_KEY:-}" ]; then
  touch /root/.ssh/authorized_keys
  grep -qxF "${PUBLIC_KEY}" /root/.ssh/authorized_keys || printf '%s\n' "${PUBLIC_KEY}" >> /root/.ssh/authorized_keys
  chmod 700 /root/.ssh
  chmod 600 /root/.ssh/authorized_keys
fi
/usr/sbin/sshd || true

echo ">>> [2/5] Configuring R2 (rclone + s5cmd env)"
R2_AK="${R2_ACCESS_KEY:-${R2_ACCESS_KEY_ID:-}}"
R2_SK="${R2_SECRET_KEY:-${R2_SECRET_ACCESS_KEY:-}}"
R2_BKT="${R2_BUCKET:-${R2_BUCKET_NAME:-}}"
R2_ACCT="${R2_ACCOUNT_ID:-}"
R2_EP="${R2_ENDPOINT_URL:-}"
R2_WORK="${R2_WORKERS:-32}"

if [ -z "${R2_EP}" ] && [ -n "${R2_ACCT}" ]; then
  R2_EP="https://${R2_ACCT}.r2.cloudflarestorage.com"
fi
R2_EP="${R2_EP%/}"

mkdir -p /root/.config/rclone
if [ -n "${R2_AK}" ] && [ -n "${R2_SK}" ] && [ -n "${R2_EP}" ]; then
  umask 077
  cat > /root/.config/rclone/rclone.conf <<EOF
[r2]
type = s3
provider = Cloudflare
access_key_id = ${R2_AK}
secret_access_key = ${R2_SK}
endpoint = ${R2_EP}
acl = private
no_check_bucket = true
EOF

  cat > /root/.emage_r2.env <<EOF
export AWS_ACCESS_KEY_ID='${R2_AK}'
export AWS_SECRET_ACCESS_KEY='${R2_SK}'
export AWS_DEFAULT_REGION='auto'
export R2_ENDPOINT_URL='${R2_EP}'
export R2_BUCKET='${R2_BKT}'
export R2_WORKERS='${R2_WORK}'
EOF
  chmod 600 /root/.emage_r2.env /root/.config/rclone/rclone.conf
  touch /root/.bashrc
  grep -qxF '[ -r /root/.emage_r2.env ] && . /root/.emage_r2.env' /root/.bashrc \
    || echo '[ -r /root/.emage_r2.env ] && . /root/.emage_r2.env' >> /root/.bashrc
  umask 022
  echo "    r2 remote + s5cmd credentials configured (endpoint masked)."
else
  echo "    WARNING: R2 credentials incomplete — set R2_ACCESS_KEY, R2_SECRET_KEY, R2_ACCOUNT_ID (or R2_ENDPOINT_URL), R2_BUCKET."
fi

echo ">>> [3/5] Installing CLI helpers (getmodel, addmodel, emage-run-job)"
install -m 0755 /app/getmodel.sh /usr/local/bin/getmodel 2>/dev/null || true
install -m 0755 /app/addmodel.sh /usr/local/bin/addmodel 2>/dev/null || true

cat > /usr/local/bin/emage-run-job <<'EOF'
#!/usr/bin/env bash
# Dropout-proof tmux runner (falls back to nohup setsid).
set -euo pipefail
if (( $# < 1 )); then
  echo "Usage: emage-run-job <command> [args...]" >&2
  exit 1
fi
LOGS_DIR="${LOGS_DIR:-/workspace/logs}"
mkdir -p "${LOGS_DIR}"
TS="$(date -u +%Y%m%d_%H%M%S)"
LOG_FILE="${LOGS_DIR}/job_${TS}.log"
JOB_CMD="$(printf '%q ' "$@")"
WRAPPER="[ -r /root/.emage_r2.env ] && . /root/.emage_r2.env; touch /tmp/emage_x_busy; trap 'rm -f /tmp/emage_x_busy' EXIT; { ${JOB_CMD}; } >> '${LOG_FILE}' 2>&1"

if command -v tmux >/dev/null 2>&1; then
  SESSION="emage_job_${TS}"
  tmux new-session -d -s "${SESSION}" "bash -lc \"${WRAPPER}\""
  echo "[emage-x] Started detached tmux session: ${SESSION} | log: ${LOG_FILE}"
else
  nohup setsid bash -lc "${WRAPPER}" >/dev/null 2>&1 < /dev/null &
  echo "[emage-x] tmux unavailable; started detached PID: $! | log: ${LOG_FILE}"
fi
EOF
chmod 0755 /usr/local/bin/emage-run-job

echo ">>> [4/5] Idle watchdog & optional auto-models"
IDLE_TIMEOUT_MIN="${IDLE_TIMEOUT_MIN:-0}"
POD_STOP_ACTION="${POD_STOP_ACTION:-stop}"
if [[ "${IDLE_TIMEOUT_MIN}" =~ ^[0-9]+$ ]] && (( IDLE_TIMEOUT_MIN > 0 )); then
  (
    idle_minutes=0
    echo "[emage-x] Idle watchdog armed: ${POD_STOP_ACTION} after ${IDLE_TIMEOUT_MIN} min idle."
    while true; do
      sleep 60
      if [ -f /tmp/emage_x_busy ]; then
        idle_minutes=0
        continue
      fi
      util="0"
      if command -v nvidia-smi >/dev/null 2>&1; then
        util="$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -d '[:space:]' || echo 0)"
      fi
      if [[ "${util}" =~ ^[0-9]+$ ]] && (( util >= 5 )); then
        idle_minutes=0
      else
        idle_minutes=$((idle_minutes + 1))
      fi
      if (( idle_minutes >= IDLE_TIMEOUT_MIN )); then
        echo "[emage-x] Idle limit reached (${IDLE_TIMEOUT_MIN} min) — running ${POD_STOP_ACTION}..."
        if [ -n "${RUNPOD_POD_ID:-}" ] && command -v runpodctl >/dev/null 2>&1; then
          if [ "${POD_STOP_ACTION}" = "remove" ]; then
            runpodctl remove pod "${RUNPOD_POD_ID}" || true
          else
            runpodctl stop pod "${RUNPOD_POD_ID}" || true
          fi
        elif [ -n "${CONTAINER_ID:-}" ] && command -v vastai >/dev/null 2>&1; then
          if [ "${POD_STOP_ACTION}" = "remove" ]; then
            vastai destroy instance "${CONTAINER_ID}" || true
          else
            vastai stop instance "${CONTAINER_ID}" || true
          fi
        fi
        exit 0
      fi
    done
  ) &
fi

if [ -n "${MODELS:-}" ]; then
  echo "    auto-loading: ${MODELS}"
  # shellcheck disable=SC2086
  /app/getmodel.sh ${MODELS} || echo "    (some bundles failed)"
else
  echo "    booting empty (fast). Load a bundle with: getmodel <name>"
fi

echo ">>> [5/5] Starting ComfyUI on :8188"
cd /app/ComfyUI
exec python main.py --listen 0.0.0.0 --port 8188
