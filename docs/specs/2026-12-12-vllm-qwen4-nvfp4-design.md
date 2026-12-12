# Design: vLLM Setup and Qwen4-35B-A3B NVFP4 (`bin/run-model multi --vllm`) for DGX Spark

**Date:** 2026-12-12
**Status:** Proposed
**Branch:** `feat/vllm-qwen4-nvfp4`

---

## Intent & Why

Enable running **Qwen4-35B-A3B NVFP4** under a tuned **vLLM** server on an NVIDIA DGX Spark (`GB10`, `aarch64`, 128 GB unified memory), launched through the repo's unified `bin/run-model` entrypoint (`bin/run-model multi --vllm`) and served under the `jzaleski/multi` OpenAI-compatible model alias so existing clients (including OpenCode's `local-multi` provider) work seamlessly.

Running Qwen4-35B-A3B NVFP4 directly via vLLM with native NVFP4 KV cache, FlashInfer kernels, Rust frontend, and built-in Multi-Token Prediction (MTP) speculative decoding delivers substantially higher throughput and long-context efficiency on DGX Spark's unified memory architecture than general-purpose runners like Ollama, while keeping all existing `llama-server` (`text`, `multi`) and Whisper (`transcription`) paths untouched.

---

## Goals, Non-Goals & Anti-Goals

### Goals
- Add `huggingface_hub` (providing the `hf` CLI) to `requirements.txt` so it is installed and updated system-wide via `bin/configure-python` on all platforms.
- Add a self-contained `bin/configure-vllm` script (wired into `bin/bootstrap` and gated by `EXTENDED_BOOTSTRAP=true` + Linux/CUDA detection) that installs vLLM into an isolated Python virtual environment and symlinks `vllm` into `~/.local/bin/`.
- Add a clean `--vllm` fork for `multi` inside `bin/run-model` that downloads (with resumable verification via `hf download`) and serves `primitive-ai/Qwen4-35B-A3B-NVFP4A16` as `jzaleski/multi` with DGX Spark-tuned multimodal, tool-calling, reasoning, NVFP4 KV cache, and MTP speculative decoding defaults.
- Preserve 100% compatibility with macOS, non-CUDA hosts, and all existing `bin/run-model` paths (`text`, `multi` GGUF, `transcription`) — no extra `requirements-*.txt` files, and clean skip when `EXTENDED_BOOTSTRAP` is unset or CUDA is absent.
- Cover both `bin/configure-vllm` and `bin/run-model multi --vllm` with fast, offline, stub-based Bash tests (`tests/test_vllm.sh`) and update `README.md` and `AGENTS.md`.

### Non-Goals
- Full CLI flag parity between `--vllm` and `llama-server` flags in `bin/run-model` (no `--cli`, `-q 2..8`, `-ngl`, `--ubatch-size`, `--load-mode`, or `text`/`transcription` vLLM support).
- Multi-preset model or speculative-decoding mode switch matrices (e.g., DFlash2 third-party plugins or SGLang launchers); existing `-m/--model` and `-- <extra args>` passthrough suffice for experimentation.
- Automated NVIDIA driver upgrades (the host operator handles upgrading the DGX Spark driver to R595+ for Qwen4 vision encoder CUDA 13.2 PTX support; `-- --language-model-only` remains available via passthrough beforehand).
- Docker container management.

### Anti-Goals
- Polluting the global `pyenv` environment (`requirements.txt` / `torch` / `openai-whisper`) with vLLM nightly pins.
- Silently breaking `bin/bootstrap` on macOS or CPU-only Linux machines.
- Installing an older stable vLLM (`<= 0.35.0`) that lacks Qwen4 architecture support due to PEP 440 pre-release version ordering.
- Regressing any existing `bin/run-model` behavior or assertions in `tests/test_run_model.sh`.

---

## Constraints

- **Target Host:** NVIDIA DGX Spark (`GB10` / `sm_121`, Linux `aarch64`, 128 GB unified CPU/GPU memory).
- **Driver:** Qwen4's vision encoder FlashAttention PTX requires NVIDIA driver **R595+** (CUDA 13.2) on GB10; text-only fallback works on R580 via `-- --language-model-only`.
- **vLLM Version:** Qwen4 (`Qwen4MoeForConditionalGeneration`) + GB10 NVFP4 KV cache require **vLLM >= 0.36.0** or the current **vLLM nightly** wheel (`https://wheels.vllm.ai/nightly`, currently versioned `0.35.0rc1.dev*`, which sorts *below* PyPI `0.35.0` under PEP 440).
- **Python Floor:** Python `>= 3.11, < 3.15` (repo `.default-python-version` is `3.14.3`, supported by vLLM 0.35+/nightly).
- **Model Checkpoint:** `primitive-ai/Qwen4-35B-A3B-NVFP4A16` (46.9 GB, Apache 2.0, `compressed-tensors` NVFP4 W4A16 routed experts + official FP8 N-gram table + updated 2026-12-07 BF16 MTP weights + BF16 attention/vision encoder). Self-describing via `config.json`; loads on stock vLLM without custom plugins.
- **Repo Conventions:** `#!/usr/bin/env bash`, `set -e;`, quoted variable expansions `"${VAR:-default}"`, `HOST` defaulting to `127.0.0.1`, port `8080` for LLM serving, `~/.local/bin` on `PATH` via `home/.jzaleskirc`, models stored under `MODELS_DIR` (default `~/.cache/models`).

---

## Approaches Considered

| Approach | Summary | Tradeoffs |
|---|---|---|
| **1. `bin/configure-vllm` (isolated venv + `~/.local/bin/vllm` symlink) + `huggingface_hub` in `requirements.txt` + `bin/run-model multi --vllm` fork (Selected)** | Self-contained vLLM venv under `~/.local/share/vllm/venv` with `~/.local/bin/vllm` symlink; `huggingface_hub` (`hf` CLI) installed system-wide via `requirements.txt`; focused `--vllm` branch inside `bin/run-model`'s `multi` block serving `primitive-ai/Qwen4-35B-A3B-NVFP4A16` as `jzaleski/multi`. | Single unified launcher (`bin/run-model`) matches repo ergonomics without introducing a separate `run-vllm` script; `hf` is available system-wide on macOS and Linux; isolated vLLM venv keeps global `pyenv`/`torch`/`whisper` clean with zero extra requirements files; small, self-contained branch in `bin/run-model` preserves all 59 existing tests. |
| **2. Standalone `bin/run-vllm` + `bin/configure-vllm` (isolated venv)** | Separate launcher script alongside `bin/run-model`. | Clean separation, but splits model launching across two top-level `bin/run-*` scripts when `bin/run-model` is already the repo's unified launcher. |
| **3. Shared `pyenv` Python + `requirements-cuda.txt` + `bin/run-vllm`** | Install vLLM directly into global `pyenv` via a conditional `requirements-cuda.txt`. | Simpler single Python environment, but pins/downgrades global `torch` (`2.14.0` vs `2.15.0`), risks dependency drift with `openai-whisper`, and adds another requirements manifest to maintain. |

**Rationale:** Approach 1 keeps `bin/run-model` as the single model launcher (`bin/run-model multi --vllm`), completely isolates vLLM's nightly Python/CUDA stack inside its own venv symlinked into `~/.local/bin/` (mirroring `bin/configure-llama-dot-cpp`), and avoids any bloat or regressions in existing `llama-server` paths.

---

## Architecture, Components & Data Flow

```
bin/bootstrap
  ├── bin/configure-python
  │     └── installs requirements.txt (huggingface_hub, openai-whisper, torch) -> system-wide `hf` CLI
  └── bin/configure-vllm (EXTENDED_BOOTSTRAP=true on Linux + CUDA)
        ├── sources rc3/cuda.bash & rc4/pyenv.bash
        ├── creates/updates venv: ~/.local/share/vllm/venv
        ├── resolves vLLM (>= 0.36.0 stable on PyPI, else latest nightly wheel for arch)
        ├── installs vllm into venv
        ├── preloads FlashInfer kernels (flashinfer download-kernels, non-fatal)
        └── symlinks ~/.local/bin/vllm

bin/run-model multi --vllm
  ├── resolves vllm (~/.local/bin -> venv -> PATH) & hf (PATH / pyenv -> ~/.local/bin -> venv)
  ├── downloads primitive-ai/Qwen4-35B-A3B-NVFP4A16 -> ~/.cache/models/<repo>
  │     (resumable hf download; writes .download-complete sentinel on success)
  └── exec vllm serve <model-dir> --served-model-name jzaleski/multi ...
        └── OpenAI-compatible HTTP API on HOST:8080 (consumed by OpenCode local-multi)
```

### Component 0: `requirements.txt`

- Add `huggingface_hub` alongside `openai-whisper` and `torch` so `bin/configure-python` installs and maintains the cross-platform `hf` CLI system-wide.

### Component 1: `bin/configure-vllm`

- **Gates (evaluated in order, before any shell-init or filesystem mutations):**
  1. CLI parsing: supports `-h/--help` and `--dry-run` (prints planned Python binary, venv path, install mode, FlashInfer kernel preload, and `~/.local/bin/vllm` symlink without network calls or filesystem mutations, then exits `0`).
  2. OS check (`Linux`-only): checks `os_type="${VLLM_UNAME_S:-"$(uname -s)"}"`; if not `Linux` (e.g., `Darwin`), logs skip message and exits `0` immediately with zero side effects on macOS hosts.
  3. `EXTENDED_BOOTSTRAP`: if unset/empty, logs skip message and exits `0` (identical to `bin/configure-llama-dot-cpp`).
  4. CUDA check: if neither `nvcc`, `/usr/local/cuda/bin/nvcc`, nor `nvidia-smi` is present, logs skip message and exits `0` (overridable for testing via `VLLM_FORCE_CUDA=true`).
- **Shell init (Linux + `EXTENDED_BOOTSTRAP` + CUDA only):** Sources `rc3/cuda.bash` and `rc4/pyenv.bash` if present (home first, repo fallback); ensures `.jzaleskirc` sourcing in `~/.bashrc` and `~/.zshrc` (unless `--dry-run`).
- **Venv creation:**
  - `VLLM_VENV_DIR="${VLLM_VENV_DIR:-"$HOME/.local/share/vllm/venv"}"`
  - Locates Python via `VLLM_PYTHON` override → `pyenv which python3` → `python3`, verifying `3.11 <= version < 3.15`.
  - Creates `"${VLLM_VENV_DIR}"` if missing and upgrades `pip` inside the venv.
- **vLLM installation:**
  - Resolution order:
    1. `VLLM_WHEEL_URL` set → install that wheel directly.
    2. `VLLM_VERSION` set → install `vllm==${VLLM_VERSION}` (or raw specifier if it already contains comparison operators).
    3. `VLLM_USE_NIGHTLY="false"` → install `vllm>=0.36.0` from PyPI.
    4. Default (`VLLM_USE_NIGHTLY="auto"`): inline Python helper queries PyPI (`https://pypi.org/pypi/vllm/json`) for any non-yanked stable release `>= 0.36.0`; if found, installs `vllm>=0.36.0`. Otherwise fetches `${VLLM_NIGHTLY_INDEX_URL}/vllm/` (default `https://wheels.vllm.ai/nightly`) and selects the latest wheel matching `uname -m` (`aarch64` or `x86_64`, excluding `+cpu`/`+rocm`/`+xpu`), installing the resolved wheel URL directly so PEP 440 ordering (`0.35.0rc1.dev* < 0.35.0`) never downgrades to stable `0.35.0`.
- **FlashInfer kernel preload:**
  - Unless `VLLM_SKIP_FLASHINFER_KERNELS="true"`, runs `"${VLLM_VENV_DIR}/bin/flashinfer" download-kernels` if executable exists; logs a warning and continues on failure so offline/transient errors don't abort setup.
- **Symlink:**
  - `mkdir -p "$HOME/.local/bin"`
  - `ln -sf "${VLLM_VENV_DIR}/bin/vllm" "$HOME/.local/bin/vllm"`
  - Prints installed `vllm --version` at completion.

### Component 2: `bin/bootstrap`

- Append `configure-vllm` to the `bin_scripts` array in `bin/bootstrap` after `configure-llama-dot-cpp`.

### Component 3: `bin/run-model` (`--vllm` fork for `multi`)

- **New CLI Flags & Environment Variables added to `bin/run-model`:**
  | Env Var | CLI Flag | Default (when `--vllm` is active) |
  |---|---|---|
  | — | `--vllm` | selects vLLM backend (supported for `multi` only) |
  | `GPU_MEMORY_UTILIZATION` | `--gpu-memory-utilization <frac>` | `0.75` |
  | — | `--download-only` | download/verify HF model into `${MODELS_DIR}/${model}` and exit `0` |
  | `VLLM_VENV_DIR` | — | `~/.local/share/vllm/venv` |
  | `VLLM_BIN` | — | auto-detected (`~/.local/bin/vllm` → venv → `PATH`) |
  | `HF_BIN` | — | auto-detected (`PATH`/pyenv → `~/.local/bin/hf` → venv fallback) |
  | `VLLM_USE_RUST_FRONTEND` | — | `1` |
  | `VLLM_ENGINE_READY_TIMEOUT_S` | — | `1800` |
- **Existing `bin/run-model` Flags & Env Vars reused by `multi --vllm`:**
  - `-H, --host` / `HOST` → `--host` (default `127.0.0.1`; if set to llama.cpp's dual-stack `0.0.0.0,::` or `::,0.0.0.0`, normalized to `::` for vLLM dual-stack bind with a stderr notice)
  - `-p, --port` / `PORT` → `--port` (default `8080`)
  - `-m, --model` / `MODEL` → HF repo ID (default `primitive-ai/Qwen4-35B-A3B-NVFP4A16`) or local model directory
  - `-c, --ctx-size` / `CTX_SIZE` → `--max-model-len` (defaults to `auto` for `--vllm` unless `CTX_SIZE` or `-c/--ctx-size` is explicitly provided; unchanged `65536` default for `llama-server`)
  - `-q, --quantization` → accepted without error and ignored under `--vllm` (checkpoint precision is fixed to NVFP4A16)
  - `--dry-run` → prints `VLLM_USE_RUST_FRONTEND=... VLLM_ENGINE_READY_TIMEOUT_S=... <vllm> serve ...` and exits `0`
  - `-- <args...>` → appended verbatim to `vllm serve` (e.g., `-- --language-model-only`)
  - `MODELS_DIR` (default `~/.cache/models`), `HF_TOKEN` (inherited by `hf`)
- **Validation Guards:**
  - `--vllm` with purpose other than `multi` → stderr `Error: --vllm is currently only supported for 'multi'. Use: bin/run-model multi --vllm` and exit `1`.
  - `--vllm` with `--cli` → stderr `Error: --cli is not supported with --vllm.` and exit `1`.
  - `--download-only` without `--vllm` → stderr `Error: --download-only is only supported with --vllm.` and exit `1`.
- **Model Resolution & Download Flow (`multi --vllm`):**
  - Default model: `primitive-ai/Qwen4-35B-A3B-NVFP4A16`.
  - If `model` starts with `/`, `./`, `../`, `~`, or exists as a local directory: treat as a local path (`local_model_dir="${model/#\~/$HOME}"`). If `--download-only` is passed on a local path, exit `1` with a clear error. If not `--dry-run` and the directory does not exist, exit `1`.
  - Otherwise treat `model` as a Hugging Face repo ID: `local_model_dir="${MODELS_DIR}/${model}"`.
  - Sentinel file: `"${local_model_dir}/.download-complete"`.
  - When not `--dry-run`: if `--download-only` is set OR the sentinel file does not exist, verify `hf` is available, run `"${HF_BIN}" download "${model}" --local-dir "${local_model_dir}"`, and `touch "${local_model_dir}/.download-complete"` only after `hf download` exits `0`. If `--download-only` is set, exit `0`.
- **vLLM Launch Arguments:**
  ```bash
  VLLM_USE_RUST_FRONTEND="${VLLM_USE_RUST_FRONTEND}" \
  VLLM_ENGINE_READY_TIMEOUT_S="${VLLM_ENGINE_READY_TIMEOUT_S}" \
  exec "${VLLM_BIN}" serve "${local_model_dir}" \
    --served-model-name "jzaleski/multi" \
    --host "${host}" \
    --port "${port}" \
    --trust-remote-code \
    --enable-prefix-caching \
    --tensor-parallel-size 1 \
    --max-model-len "${vllm_ctx_size}" \
    --disable-flashinfer-autotune \
    --kv-cache-dtype nvfp4 \
    --attention-config.indexer_kv_dtype fp8 \
    --gpu-memory-utilization "${gpu_memory_utilization}" \
    --enable-auto-tool-choice \
    --tool-call-parser qwen4 \
    --reasoning-parser qwen4 \
    --speculative-config '{"method":"mtp","num_speculative_tokens":3,"index_share_for_mtp_iteration":true}' \
    "${extra_args[@]}"
  ```

---

## Error Handling & Testing Approach

### Error Handling
- `--vllm` on `text`/`transcription`, `--vllm` with `--cli`, or `--download-only` without `--vllm` → clear stderr error and exit `1`.
- Missing required option value or unknown flag → stderr message and exit `1`.
- Missing `vllm` binary (when not `--dry-run`) → stderr message directing the user to run `EXTENDED_BOOTSTRAP=true bin/configure-vllm` and exit `1`.
- Missing `hf` binary (when download is required and not `--dry-run`) → stderr message directing the user to run `bin/configure-python` (or `pip install -r requirements.txt`) and exit `1`.
- Failed `hf download` → stderr message and exit `1`; sentinel `.download-complete` is NOT created so the next run cleanly resumes.
- Unsuitable Python version in `bin/configure-vllm` (`< 3.11` or `>= 3.15`) → stderr message directing to `bin/configure-python` and exit `1`.
- Failed nightly wheel index fetch or no matching architecture wheel → stderr message suggesting `VLLM_WHEEL_URL` override and exit `1`.
- Non-Linux OS or missing CUDA in `bin/configure-vllm` → informative stdout skip message and exit `0`.

### Testing (`tests/test_vllm.sh`)
Offline, deterministic Bash test harness (no GPU or network access required) matching `tests/test_run_model.sh`:
1. `bin/run-model multi --vllm --dry-run` defaults: verifies `vllm serve`, `${MODELS_DIR}/primitive-ai/Qwen4-35B-A3B-NVFP4A16`, `--served-model-name jzaleski/multi`, `--host 127.0.0.1`, `--port 8080`, `--max-model-len auto`, `--gpu-memory-utilization 0.75`, `--kv-cache-dtype nvfp4`, `--attention-config.indexer_kv_dtype fp8`, `--tool-call-parser qwen4`, `--reasoning-parser qwen4`, MTP `--speculative-config`, `VLLM_USE_RUST_FRONTEND=1`, `VLLM_ENGINE_READY_TIMEOUT_S=1800`.
2. CLI & environment overrides (`HOST`, `HOST="0.0.0.0,::"` → `--host ::`, `PORT`, `-H`, `-p`, `-m`, `-c`, `CTX_SIZE`, `-q` accepted/ignored, `--gpu-memory-utilization`, `GPU_MEMORY_UTILIZATION`, `-- --language-model-only`).
3. Local model directory path vs. HF repo ID resolution under `MODELS_DIR`.
4. Stubbed `hf` + `vllm` binaries in a temp dir:
   - First run invokes `hf download` and creates `.download-complete`, then execs `vllm`.
   - Second run skips `hf download` because `.download-complete` exists.
   - Failed `hf download` exits non-zero and does NOT create `.download-complete`.
   - `--download-only` downloads, creates sentinel, and does NOT invoke `vllm`.
5. Error cases: `text --vllm`, `transcription --vllm`, `multi --vllm --cli`, `--download-only` without `--vllm`, `--download-only` on local path, missing `vllm` binary.
6. `bin/configure-vllm`:
   - Exits `0` with skip notice on non-Linux hosts (`VLLM_UNAME_S=Darwin`, even with `EXTENDED_BOOTSTRAP=true`).
   - Exits `0` with skip notice when `EXTENDED_BOOTSTRAP` is unset.
   - `--dry-run` with `EXTENDED_BOOTSTRAP=true` and `VLLM_FORCE_CUDA=true` prints planned venv path and `~/.local/bin/vllm` symlink without network calls or filesystem mutations.
   - `bin/bootstrap` contains `configure-vllm` in `bin_scripts`.
7. Existing suites (`bash tests/test_run_model.sh`, `bash tests/test_opencode_wrapper.sh`, `python3 -m unittest discover -s tests`) continue passing with zero regressions.

---

## Decisions & Author Calls

- **User-decided:**
  - `bin/configure-vllm` script name, wired into `bin/bootstrap` under `EXTENDED_BOOTSTRAP`.
  - Self-contained isolated Python venv for vLLM with `~/.local/bin/vllm` symlink (no `requirements-cuda.txt`).
  - `huggingface_hub` (`hf` CLI) added to `requirements.txt` for system-wide installation via `bin/configure-python`.
  - Fork `multi` to vLLM via a flag inside `bin/run-model` (`bin/run-model multi --vllm`) rather than a separate `bin/run-vllm` script.
  - Default checkpoint: `primitive-ai/Qwen4-35B-A3B-NVFP4A16` with multimodal vision + built-in MTP speculative decoding, served as `jzaleski/multi`.
  - Keep it focused (no preset/spec-mode switching flag matrix).
  - Host NVIDIA driver will be upgraded to R595+ by the user.
- **Author's calls (left clean and overridable via env vars):**
  - Flag name `--vllm` in `bin/run-model` (with `--gpu-memory-utilization` and `--download-only`).
  - Isolated venv located at `~/.local/share/vllm/venv` (`VLLM_VENV_DIR` override) and symlinks `vllm` into `~/.local/bin/vllm`.
  - Default port `8080` (matches `bin/run-model multi` and `AGENTS.md`; pass `-p 8081` or `PORT=8081` to match `opencode.json` when running alongside `local-text`).
  - Default `--max-model-len auto` for `--vllm` (vLLM DGX Spark recipe default; pass `-c 65536` or `CTX_SIZE=65536` to pin; `llama-server` retains `65536` default).
  - Models stored under `${MODELS_DIR}/<hf-repo>` with a `.download-complete` sentinel for resumable downloads and fast offline restarts.
  - Nightly wheel resolver auto-prefers stable PyPI once `vllm >= 0.36.0` is released, and falls back to direct nightly wheel URL resolution until then (bypassing PEP 440 pre-release sort conflict against `0.35.0`).
