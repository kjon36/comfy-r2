# Emage X `comfy-r2` Cloud Docker Kit ("Empty Fridge" Architecture)

One-time cloud-built container image for **RunPod** and **Vast.ai** — **zero Docker install on your PC**, **zero models baked into the image**, and **zero secrets in Git**.

- **Empty Fridge (`ghcr.io/<owner>/comfy-r2:latest`)**: PyTorch `2.9.1` + **CUDA `12.8`** runtime (works across **Ampere `A40`**, **Ada `RTX 4090`/`L40S`**, and **Blackwell `RTX 5090`**) + ComfyUI + `s5cmd v2.2.2` (32 workers) + `rclone` + `tmux` (`emage-run-job`) + optional `IDLE_TIMEOUT_MIN` watchdog.
- **Food (`r2:emage-x-models/comfy-models/<name>/`)**: Store each AI model once in Cloudflare R2; pull only the bundle you need per session with `getmodel <name>`.

---

## 1. Build Once on GitHub (`$0` Free)
1. Create a **Public** (recommended: unlimited free Actions minutes + zero GHCR storage anxiety since this repo holds **zero keys and zero models**) GitHub repo named `comfy-r2`.
2. Push/upload the 5 build files from this folder (`Dockerfile`, `start.sh`, `getmodel.sh`, `addmodel.sh`, `.github/workflows/build.yml`).
3. Open **Actions -> build-image** and wait for the green checkmark (~6–10 min first build; disk-cleanup step prevents `"no space left on device"`).
4. Make the GHCR package **Public**: `https://github.com/<username>?tab=packages` -> `comfy-r2` -> **Package settings -> Danger Zone -> Change visibility -> Public**.

---

## 2. RunPod Template (Once)
- **Container Image**: `ghcr.io/<lowercase-github-username>/comfy-r2:latest`
- **Container Disk**: `60 GB`
- **Ports**: HTTP `8188` | TCP `22`
- **Environment Variables** (add in RunPod dashboard — NEVER commit to Git):
  - `R2_ACCESS_KEY` = your R2 Access Key ID
  - `R2_SECRET_KEY` = your R2 Secret Access Key
  - `R2_ACCOUNT_ID` = your Cloudflare Account ID
  - `R2_BUCKET` = `emage-x-models`
  - `PUBLIC_KEY` = contents of `~/.ssh/id_ed25519.pub` *(public key ONLY — never private `id_ed25519`!)*
  - *(Optional)* `IDLE_TIMEOUT_MIN=15` for unattended batch runs (default `0` = off for interactive editing)
  - *(Optional)* `MODELS=qwen2512` to auto-load at boot

---

## 3. Vast.ai Template (Once)
- **Image Path**: `ghcr.io/<lowercase-github-username>/comfy-r2:latest`
- **Ports**: `8188`, `22`
- **Recommended SSH**: Add `~/.ssh/id_ed25519.pub` in **Vast Account -> SSH Keys** (avoids space-quoting issues inside `-e PUBLIC_KEY=...`).
- **Docker Options**:
  ```text
  -e R2_ACCESS_KEY=YOUR_ACCESS_KEY_ID -e R2_SECRET_KEY=YOUR_SECRET_ACCESS_KEY -e R2_ACCOUNT_ID=YOUR_ACCOUNT_ID -e R2_BUCKET=emage-x-models
  ```

---

## 4. Commercial-Safe `addmodel` Examples (Run Once per Model on Any Pod)
```bash
# Qwen-Image-2512 (Apache 2.0 — readable headlines & graphics)
addmodel qwen2512 Comfy-Org/Qwen-Image_ComfyUI split_files/diffusion_models/qwen_image_2512_fp8_e4m3fn.safetensors diffusion_models
addmodel qwen2512 Comfy-Org/Qwen-Image_ComfyUI split_files/text_encoders/qwen_2.5_vl_7b_fp8_scaled.safetensors text_encoders
addmodel qwen2512 Comfy-Org/Qwen-Image_ComfyUI split_files/vae/qwen_image_vae.safetensors vae

# Pull only what you need on future pods:
getmodel --list
getmodel qwen2512
```

> **License & Scope Guardrails**: Do **NOT** pull `LTX`/`Wan 2.1` generative video models (studio rule), and do **NOT** use `k2-fsa/OmniVoice` pretrained weights on monetized YouTube channels (`CC-BY-NC` non-commercial weights — use `Kokoro-82M` or `Qwen3-TTS` `Apache 2.0` instead).
