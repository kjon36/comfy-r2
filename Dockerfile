ARG BASE_IMAGE=pytorch/pytorch:2.9.1-cuda12.8-cudnn9-runtime
FROM ${BASE_IMAGE}

ENV DEBIAN_FRONTEND=noninteractive PYTHONUNBUFFERED=1
WORKDIR /app

# Core runtime + OpenCV X11/GL libs + SSH + tmux for dropout-proof jobs
RUN apt-get update && apt-get install -y --no-install-recommends \
    git curl unzip zstd ffmpeg openssh-server tmux ca-certificates \
    libx11-6 libgl1 libglib2.0-0 libegl1 libgles2 \
 && rm -rf /var/lib/apt/lists/*

# Fast multi-worker R2 pulls (s5cmd) + Google Drive/R2 fallback (rclone)
RUN S5CMD_VER="2.2.2" \
 && curl -fsSL "https://github.com/peak/s5cmd/releases/download/v${S5CMD_VER}/s5cmd_${S5CMD_VER}_Linux-64bit.tar.gz" -o /tmp/s5cmd.tar.gz \
 && tar -xzf /tmp/s5cmd.tar.gz -C /tmp s5cmd \
 && install -m 0755 /tmp/s5cmd /usr/local/bin/s5cmd \
 && rm -f /tmp/s5cmd /tmp/s5cmd.tar.gz \
 && curl -fsSL https://rclone.org/install.sh | bash

# Empty-fridge ComfyUI (zero models baked in; models live in Cloudflare R2)
RUN git clone --depth 1 https://github.com/comfyanonymous/ComfyUI /app/ComfyUI \
 && pip install --no-cache-dir -r /app/ComfyUI/requirements.txt "huggingface_hub[cli]"

COPY start.sh addmodel.sh getmodel.sh /app/
RUN sed -i 's/\r$//' /app/start.sh /app/addmodel.sh /app/getmodel.sh \
 && chmod +x /app/start.sh /app/addmodel.sh /app/getmodel.sh

EXPOSE 8188 22
CMD ["/app/start.sh"]
