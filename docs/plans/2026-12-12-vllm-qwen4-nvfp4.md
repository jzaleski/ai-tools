# vLLM Setup & Qwen4-35B-A3B NVFP4 (`bin/run-model multi --vllm`) Implementation Plan

> **For agentic workers:** Use skills/coder to implement each task. Read the full task description — don't summarize or skip steps.

**Goal:** Add `huggingface_hub` to `requirements.txt`, a Linux/CUDA `bin/configure-vllm` installer wired into `bin/bootstrap`, a `--vllm` backend fork for `multi` inside `bin/run-model` serving `primitive-ai/Qwen4-35B-A3B-NVFP4A16` as `jzaleski/multi`, an offline test suite `tests/test_vllm.sh`, and updated `README.md`/`AGENTS.md` docs.

**Architecture:** `bin/configure-vllm` creates an isolated Python virtual environment at `~/.local/share/vllm/venv`, resolves either PyPI `vllm>=0.36.0` or the latest matching-architecture CUDA nightly wheel from `https://wheels.vllm.ai/nightly/vllm/`, preloads FlashInfer kernels (non-fatal), and symlinks `~/.local/bin/vllm`. `bin/run-model multi --vllm` uses the system-wide `hf` CLI (from `requirements.txt`) to download `primitive-ai/Qwen4-35B-A3B-NVFP4A16` into `${MODELS_DIR}/<repo>` with a `.download-complete` sentinel, then `exec`s `vllm serve` with DGX Spark GB10 defaults (`jzaleski/multi`, NVFP4 KV cache, FP8 indexer, MTP-3, Rust frontend).

**Tech Stack:** Bash (`#!/usr/bin/env bash`, `set -e;`), Python 3.11–3.14 (`venv`, `urllib.request`, `pip`), `huggingface_hub` (`hf`), `vllm`.

**Spec:** `docs/specs/2026-12-12-vllm-qwen4-nvfp4-design.md`

## Global Constraints

- Bash scripts must use `#!/usr/bin/env bash`, `set -e;`, and quoted variable expansions (`"${VAR:-default}"`).
- `bin/configure-vllm` must short-circuit with exit `0` and zero filesystem side effects on non-Linux hosts (`uname -s != Linux`, testable via `VLLM_UNAME_S`).
- `bin/configure-vllm` must gate installation on `EXTENDED_BOOTSTRAP` being non-empty and CUDA availability (`nvcc`, `/usr/local/cuda/bin/nvcc`, or `nvidia-smi`; testable via `VLLM_FORCE_CUDA=true`).
- `bin/configure-vllm` requires Python `>= 3.11, < 3.15` and must NOT modify `requirements.txt` or install vLLM into global `pyenv`.
- `requirements.txt` adds `huggingface_hub` (cross-platform) and no `requirements-*.txt` files are introduced.
- `bin/run-model` defaults remain `HOST=127.0.0.1`, `PORT=8080`, `MODELS_DIR=~/.cache/models`, and alias `jzaleski/multi`; all 59 assertions in `tests/test_run_model.sh` must continue passing unchanged.
- Do not commit with `git push`; use `-c user.name="Jonathan W. Zaleski" -c user.email="JonathanZaleski@gmail.com"` if local git identity is unset on this host.

## Review Focus

1. **Dual-stack `HOST` normalization under `--vllm`:** `HOST="0.0.0.0,::"` and `HOST="::,0.0.0.0"` must normalize to `--host ::` with a stderr notice for `vllm serve` (which rejects comma-separated hosts), while leaving `llama-server` host handling untouched.
2. **Interrupted `hf download` recovery:** If `hf download` fails after partially creating files (including `config.json`) in `${MODELS_DIR}/<repo>`, `.download-complete` must NOT be written so the next run resumes downloading.
3. **`CTX_SIZE` / `-c` default isolation:** `llama-server` (`text`, `multi`) keeps default `65536`, whereas `multi --vllm` defaults to `--max-model-len auto` unless `-c/--ctx-size` or `CTX_SIZE` is explicitly set.
4. **Darwin zero-side-effect short-circuit:** Running `EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin bin/configure-vllm` with a fresh empty `HOME` must exit `0` without creating `.bashrc`, `.zshrc`, `.local/share/vllm`, or `.local/bin`.
5. **PEP 440 nightly wheel resolution:** When PyPI latest stable is `0.35.0` (`< 0.36.0`), the wheel resolver must select the matching-architecture CUDA wheel (`aarch64` or `x86_64`, excluding `+cpu`/`+rocm`/`+xpu`) from the nightly HTML index; when PyPI reports `0.36.0+`, it must return `vllm>=0.36.0`.

---

### Task 1: `requirements.txt`, `bin/bootstrap`, `bin/configure-vllm`, and Configure Tests

**Files:**
- Modify: `requirements.txt:1-2`
- Modify: `bin/bootstrap:66-74`
- Create: `bin/configure-vllm` (executable `chmod +x`)
- Create: `tests/test_vllm.sh` (executable `chmod +x` — Section 1 covering `requirements.txt`, `bin/bootstrap`, and `bin/configure-vllm`)

**Interfaces:**
- Consumes: `home/.jzaleski/init/rc3/cuda.bash`, `home/.jzaleski/init/rc4/pyenv.bash`, `bin/bootstrap` `bin_scripts` array.
- Produces:
  - `requirements.txt` containing `huggingface_hub`, `openai-whisper`, `torch`.
  - `bin/bootstrap` invoking `configure-vllm` after `configure-llama-dot-cpp`.
  - `bin/configure-vllm` CLI: supports `-h/--help`, `--dry-run`, `--resolve-spec` (helper flag for offline unit testing of PyPI/nightly wheel resolution against `VLLM_PYPI_JSON_URL` and `VLLM_NIGHTLY_INDEX_URL`, outputting the resolved pip install target and exiting `0`), and env vars `EXTENDED_BOOTSTRAP`, `VLLM_UNAME_S`, `VLLM_UNAME_M`, `VLLM_FORCE_CUDA`, `VLLM_VENV_DIR` (default `$HOME/.local/share/vllm/venv`), `VLLM_PYTHON`, `VLLM_WHEEL_URL`, `VLLM_VERSION`, `VLLM_USE_NIGHTLY` (default `auto`), `VLLM_NIGHTLY_INDEX_URL` (default `https://wheels.vllm.ai/nightly`), `VLLM_PYPI_JSON_URL` (default `https://pypi.org/pypi/vllm/json`), `VLLM_SKIP_FLASHINFER_KERNELS`.
  - Symlink produced on real install: `$HOME/.local/bin/vllm -> ${VLLM_VENV_DIR}/bin/vllm`.

- [ ] **Step 1: Write failing tests in `tests/test_vllm.sh` (Section 1: `requirements.txt`, `bin/bootstrap`, `bin/configure-vllm`)**

Create `tests/test_vllm.sh` (`chmod +x`) using the same `assert_contains` / `assert_not_contains` / `assert_exit_code` helpers as `tests/test_run_model.sh`, with test cases:
- `requirements.txt` contains `huggingface_hub`, `openai-whisper`, and `torch`.
- `bin/bootstrap` contains `configure-vllm` in `bin_scripts` after `configure-llama-dot-cpp`.
- `bin/configure-vllm --help` exits `0` and mentions `EXTENDED_BOOTSTRAP` and `VLLM_VENV_DIR`.
- Darwin zero-side-effect short-circuit: with `HOME` set to a fresh `mktemp -d` under `/tmp/opencode`, `EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin bin/configure-vllm` exits `0`, prints `Linux`, and creates NONE of `$HOME/.bashrc`, `$HOME/.zshrc`, `$HOME/.local/share/vllm`, or `$HOME/.local/bin`.
- `EXTENDED_BOOTSTRAP` unset on Linux (`VLLM_UNAME_S=Linux EXTENDED_BOOTSTRAP="" bin/configure-vllm`) exits `0` and prints `EXTENDED_BOOTSTRAP is not set`.
- Missing CUDA on Linux (`VLLM_UNAME_S=Linux EXTENDED_BOOTSTRAP=true VLLM_FORCE_CUDA=false PATH="/usr/bin:/bin" bin/configure-vllm` when probing with no CUDA — note: since host has `/usr/local/cuda/bin/nvcc`, allow `VLLM_FORCE_CUDA=false` to force CUDA-absent for deterministic testing!) exits `0` and prints `CUDA not detected`.
- `--dry-run` with `VLLM_UNAME_S=Linux EXTENDED_BOOTSTRAP=true VLLM_FORCE_CUDA=true` and temp `HOME`: exits `0`, prints `${HOME}/.local/share/vllm/venv`, `${HOME}/.local/bin/vllm`, and creates neither directory.
- `--resolve-spec` offline fixture tests (using `file://` URLs pointing to temp JSON and HTML files in `/tmp/opencode`):
  - Fixture A: PyPI JSON with latest release `0.35.0` + nightly HTML with `vllm-0.35.0rc1.dev863+ga7369709c-cp38-abi3-manylinux_2_28_aarch64.whl`, `vllm-0.35.0rc1.dev863+ga7369709c+cpu-cp38-abi3-manylinux_2_39_aarch64.whl`, `vllm-0.35.0rc1.dev863+ga7369709c-cp38-abi3-manylinux_2_28_x86_64.whl`, and `VLLM_UNAME_M=aarch64` → outputs `https://wheels.vllm.ai/nightly/vllm/vllm-0.35.0rc1.dev863+ga7369709c-cp38-abi3-manylinux_2_28_aarch64.whl` (or `<base>/vllm-0.35.0rc1.dev863+ga7369709c-cp38-abi3-manylinux_2_28_aarch64.whl`) and does NOT contain `+cpu` or `x86_64`.
  - Fixture B: PyPI JSON with release `0.36.0` → outputs `vllm>=0.36.0`.
  - Fixture C: `VLLM_WHEEL_URL="https://example.test/custom.whl"` → outputs `https://example.test/custom.whl`.
  - Fixture D: `VLLM_VERSION="0.36.1"` → outputs `vllm==0.36.1`.

- [ ] **Step 2: Run `bash tests/test_vllm.sh` to verify it fails**

Run: `bash tests/test_vllm.sh`
Expected: FAIL (missing `huggingface_hub`, missing `configure-vllm` in `bin/bootstrap`, missing `bin/configure-vllm`).

- [ ] **Step 3: Update `requirements.txt` and `bin/bootstrap`, and create `bin/configure-vllm`**

1. In `requirements.txt`, add `huggingface_hub` (alphabetized or appended: `huggingface_hub`, `openai-whisper`, `torch`).
2. In `bin/bootstrap`, add `configure-vllm \` after `configure-llama-dot-cpp \` in the `bin_scripts` array.
3. Create `bin/configure-vllm` (`chmod +x`) implementing:
   - `#!/usr/bin/env bash`, `set -e;`, `repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"`.
   - CLI parsing (`-h|--help`, `--dry-run`, `--resolve-spec`; unknown flag exits `1`).
   - If `--resolve-spec`, invoke the Python wheel-resolver directly and exit `0` (bypasses OS/EXTENDED_BOOTSTRAP/CUDA gates so it is pure and testable anywhere).
   - Gate 1 (Linux-only, BEFORE any shell-init sourcing or filesystem access): `os_type="${VLLM_UNAME_S:-"$(uname -s 2>/dev/null || echo "unknown")"}"`; if `[ "${os_type}" != "Linux" ]`, echo skip message and `exit 0`.
   - Gate 2 (`EXTENDED_BOOTSTRAP`): if `[ -z "${EXTENDED_BOOTSTRAP:-}" ]`, echo `"EXTENDED_BOOTSTRAP is not set, skipping vLLM setup."` and `exit 0`.
   - Source `rc3/cuda.bash` and `rc4/pyenv.bash` if present (home first, repo fallback).
   - Gate 3 (CUDA check): honor `VLLM_FORCE_CUDA=true` / `VLLM_FORCE_CUDA=false`; otherwise check `command -v nvcc`, `-x /usr/local/cuda/bin/nvcc`, or `command -v nvidia-smi`. If false, echo `"NVIDIA CUDA not detected, skipping vLLM setup."` and `exit 0`.
   - Locate Python (`VLLM_PYTHON` → `pyenv which python3` → `command -v python3`) and validate `3.11 <= (major, minor) < 3.15` (exit `1` with actionable error directing to `bin/configure-python` if invalid).
   - `VLLM_VENV_DIR="${VLLM_VENV_DIR:-"$HOME/.local/share/vllm/venv"}"`
   - If `--dry-run`, print planned Python binary, `VLLM_VENV_DIR`, install mode (`VLLM_WHEEL_URL` / `VLLM_VERSION` / `VLLM_USE_NIGHTLY`), FlashInfer preload setting, and symlink `$HOME/.local/bin/vllm -> ${VLLM_VENV_DIR}/bin/vllm`, then `exit 0` (zero filesystem mutations, zero network calls).
   - Ensure `.jzaleskirc` sourcing line in `$HOME/.bashrc` and `$HOME/.zshrc` (matching `bin/configure-llama-dot-cpp`).
   - Create venv if `"${VLLM_VENV_DIR}/bin/python"` missing; upgrade `pip`.
   - Resolve vLLM install target using the shared Python resolver function (handles `VLLM_WHEEL_URL`, `VLLM_VERSION`, `VLLM_USE_NIGHTLY=false`, and `auto` checking PyPI JSON for non-yanked stable release `>= (0, 36, 0)` before selecting the latest matching-arch CUDA wheel from `${VLLM_NIGHTLY_INDEX_URL}/vllm/` excluding `+cpu`/`+rocm`/`+xpu`; on fetch/match error, exit `1` with stderr hint for `VLLM_WHEEL_URL`).
   - Install resolved target via `"${VLLM_VENV_DIR}/bin/pip" install --upgrade "${install_target}"`.
   - Unless `VLLM_SKIP_FLASHINFER_KERNELS="true"`, run `"${VLLM_VENV_DIR}/bin/flashinfer" download-kernels` if executable exists (non-fatal warning on failure).
   - `mkdir -p "$HOME/.local/bin"` and `ln -sf "${VLLM_VENV_DIR}/bin/vllm" "$HOME/.local/bin/vllm"`.
   - Print `"$HOME/.local/bin/vllm" --version || true`.

- [ ] **Step 4: Run `bash tests/test_vllm.sh` and syntax check to verify pass**

Run: `bash -n bin/configure-vllm bin/bootstrap && bash tests/test_vllm.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit**

```bash
git add requirements.txt bin/bootstrap bin/configure-vllm tests/test_vllm.sh
git -c user.name="Jonathan W. Zaleski" -c user.email="JonathanZaleski@gmail.com" commit -m "feat(vllm): add configure-vllm, bootstrap entry, and huggingface_hub requirement"
```

---

### Task 2: Update `README.md` and `AGENTS.md` Documentation

**Files:**
- Modify: `README.md` (Project Structure tree, Bootstrap Scripts table, `run-model` CLI options & usage examples, Model Mapping table, Architecture note, Testing section if present)
- Modify: `AGENTS.md` (Project Overview, Project Structure tree, Build/Test Commands, Environment Variables, Bootstrap System table)

**Interfaces:**
- Consumes: Exact script/flag/env-var names from spec (`bin/configure-vllm`, `bin/run-model multi --vllm`, `--gpu-memory-utilization`, `--download-only`, `primitive-ai/Qwen4-35B-A3B-NVFP4A16`, `jzaleski/multi`, `huggingface_hub` in `requirements.txt`, `tests/test_vllm.sh`).
- Produces: Up-to-date repository documentation matching implemented behavior.

- [ ] **Step 1: Update `AGENTS.md`**

Add/update:
- Project Structure: add `bin/configure-vllm` (`Installs vLLM into isolated venv ~/.local/share/vllm/venv and symlinks ~/.local/bin/vllm (Linux/CUDA, EXTENDED_BOOTSTRAP=true)`), `tests/test_vllm.sh`, and update `requirements.txt` comment to `(huggingface_hub, openai-whisper, torch)`.
- Build/Test Commands: add `./bin/run-model multi --vllm` example and `bash tests/test_vllm.sh`.
- Bootstrap System table: update `bin/configure-python` row to list `huggingface_hub, openai-whisper, torch`, and add `bin/configure-vllm` row.
- Environment Variables / Architecture note: mention `--vllm` option for `multi` (`primitive-ai/Qwen4-35B-A3B-NVFP4A16`, `jzaleski/multi`, `GPU_MEMORY_UTILIZATION=0.75`, DGX Spark GB10 / CUDA).

- [ ] **Step 2: Update `README.md`**

Add/update:
- Project Structure: add `bin/configure-vllm`, `tests/test_vllm.sh`, and update `requirements.txt` comment to `(huggingface_hub, openai-whisper, torch)`.
- Bootstrap Scripts table: update `bin/configure-python` row (`huggingface_hub`, `openai-whisper`, `torch`) and add `bin/configure-vllm` row.
- `run-model` CLI Options & Model Mapping & Usage: document `--vllm` (for `multi`, serving `primitive-ai/Qwen4-35B-A3B-NVFP4A16` as `jzaleski/multi` on Linux/CUDA with NVFP4 KV cache, FP8 indexer, MTP-3, and `0.0.0.0,::` → `::` dual-stack normalization), `--gpu-memory-utilization <fraction>` (default `0.75`), `--download-only`, and example `HOST="0.0.0.0,::" ./bin/run-model multi --vllm -p 8081 -c 262144`.

- [ ] **Step 3: Verify docs consistency & test suite**

Run: `python3 -m unittest discover -s tests`
Expected: PASS (OpenCode V2 structural contract tests + Whisper tests unaffected).

- [ ] **Step 4: Commit**

```bash
git add AGENTS.md README.md
git -c user.name="Jonathan W. Zaleski" -c user.email="JonathanZaleski@gmail.com" commit -m "docs: document configure-vllm, run-model --vllm, and huggingface_hub"
```

---

### Task 3: Add `--vllm` Fork for `multi` in `bin/run-model` + Extend `tests/test_vllm.sh`

**Files:**
- Modify: `bin/run-model` (binary finders, help text, CLI flag parsing, validation guards, `multi --vllm` download & launch block)
- Modify: `tests/test_vllm.sh` (append Section 2 covering `bin/run-model multi --vllm`)

**Interfaces:**
- Consumes: `bin/configure-vllm` symlink location (`$HOME/.local/bin/vllm` and `${VLLM_VENV_DIR:-"$HOME/.local/share/vllm/venv"}/bin/vllm`), `hf` CLI (`PATH`/pyenv → `$HOME/.local/bin/hf` → venv fallback), existing `tests/test_vllm.sh` helpers and summary counters (`PASSED`, `FAILED`).
- Produces: `bin/run-model multi --vllm` supporting `-H/--host`/`HOST` (with `0.0.0.0,::` and `::,0.0.0.0` → `::`), `-p/--port`/`PORT` (default `8080`), `-m/--model`/`MODEL` (default `primitive-ai/Qwen4-35B-A3B-NVFP4A16` or local dir), `-c/--ctx-size`/`CTX_SIZE` (default `auto` for `--vllm`; `65536` unchanged for `llama-server`), `-q/--quantization` (accepted & ignored), `--gpu-memory-utilization`/`GPU_MEMORY_UTILIZATION` (default `0.75`), `--download-only`, `--dry-run`, `-- <extra args>`.

- [ ] **Step 1: Append failing tests to `tests/test_vllm.sh` (Section 2: `bin/run-model multi --vllm`)**

Insert tests before the final summary block in `tests/test_vllm.sh`:
- `bin/run-model multi --vllm --dry-run`: exits `0`, contains `VLLM_USE_RUST_FRONTEND=1`, `VLLM_ENGINE_READY_TIMEOUT_S=1800`, `serve`, `primitive-ai/Qwen4-35B-A3B-NVFP4A16`, `--served-model-name jzaleski/multi`, `--host 127.0.0.1`, `--port 8080`, `--trust-remote-code`, `--enable-prefix-caching`, `--tensor-parallel-size 1`, `--max-model-len auto`, `--disable-flashinfer-autotune`, `--kv-cache-dtype nvfp4`, `--attention-config.indexer_kv_dtype fp8`, `--gpu-memory-utilization 0.75`, `--enable-auto-tool-choice`, `--tool-call-parser qwen4`, `--reasoning-parser qwen4`, `"method":"mtp"`, `"num_speculative_tokens":3`, `"index_share_for_mtp_iteration":true`.
- Dual-stack `HOST="0.0.0.0,::"` and `HOST="::,0.0.0.0"` with `multi --vllm --dry-run`: exits `0`, contains `--host ::`, does NOT contain `--host 0.0.0.0,::`, and logs normalization notice to stderr.
- Overrides: `bin/run-model multi --vllm -q 6 -p 8081 -c 262144 --gpu-memory-utilization 0.80 --dry-run -- --language-model-only`: exits `0`, contains `--port 8081`, `--max-model-len 262144`, `--gpu-memory-utilization 0.80`, `--language-model-only`.
- Env overrides: `CTX_SIZE=131072 GPU_MEMORY_UTILIZATION=0.70 PORT=8089 HOST=0.0.0.0 bin/run-model multi --vllm --dry-run`: exits `0`, contains `--max-model-len 131072`, `--gpu-memory-utilization 0.70`, `--port 8089`, `--host 0.0.0.0`.
- Local directory model path: `bin/run-model multi --vllm -m /tmp/opencode/local-model --dry-run`: exits `0`, passes `/tmp/opencode/local-model` directly (not prefixed with `MODELS_DIR`).
- Stubbed `hf` & `vllm` download/sentinel lifecycle in a temp dir:
  - First run (no sentinel): invokes stub `hf download primitive-ai/Qwen4-35B-A3B-NVFP4A16 --local-dir <dir>`, creates `<dir>/.download-complete`, then invokes stub `vllm serve <dir> ...`.
  - Second run (sentinel exists): skips `hf` completely and invokes stub `vllm`.
  - Failed `hf` download (stub creates `config.json` then exits `1`): `bin/run-model` exits non-zero and `<dir>/.download-complete` does NOT exist.
  - `--download-only`: invokes stub `hf download`, creates `.download-complete`, exits `0`, and does NOT invoke stub `vllm`.
- Error cases:
  - `bin/run-model text --vllm --dry-run` → exits non-zero, stderr contains `only supported for 'multi'`.
  - `bin/run-model transcription --vllm --dry-run` → exits non-zero, stderr contains `only supported for 'multi'`.
  - `bin/run-model multi --vllm --cli --dry-run` → exits non-zero, stderr contains `--cli is not supported with --vllm`.
  - `bin/run-model multi --download-only --dry-run` → exits non-zero, stderr contains `--download-only is only supported with --vllm`.
  - `bin/run-model multi --vllm -m /tmp/opencode/some-dir --download-only` → exits non-zero.
  - Missing `vllm` binary (`VLLM_BIN=/nonexistent/vllm`, pre-stamped sentinel dir) → exits non-zero, stderr contains `EXTENDED_BOOTSTRAP=true bin/configure-vllm`.

- [ ] **Step 2: Run `bash tests/test_vllm.sh` to verify Section 2 fails**

Run: `bash tests/test_vllm.sh`
Expected: FAIL on unknown option `--vllm`.

- [ ] **Step 3: Implement the `--vllm` fork in `bin/run-model`**

1. Add `VLLM_VENV_DIR="${VLLM_VENV_DIR:-"$HOME/.local/share/vllm/venv"}"`, `find_vllm()` (checks `$HOME/.local/bin/vllm`, `${VLLM_VENV_DIR}/bin/vllm`, `/usr/local/bin/vllm`, `PATH`), and `find_hf()` (checks `command -v hf`, `pyenv which hf`, `$HOME/.local/bin/hf`, `${VLLM_VENV_DIR}/bin/hf`), plus `VLLM_BIN="${VLLM_BIN:-"$(find_vllm)"}"` and `HF_BIN="${HF_BIN:-"$(find_hf)"}"`.
2. Update `print_help()` to document `--vllm`, `--gpu-memory-utilization <fraction>`, and `--download-only`.
3. Track `ctx_size_set="false"` (`[[ -n "${CTX_SIZE:-}" ]] && ctx_size_set="true"`), set `ctx_size_set="true"` when `-c`/`--ctx-size` is parsed, and add variables + CLI cases for:
   - `use_vllm="false"` (`--vllm`)
   - `gpu_memory_utilization="${GPU_MEMORY_UTILIZATION:-"0.75"}"` (`--gpu-memory-utilization`, `--gpu-memory-utilization=*`)
   - `download_only="false"` (`--download-only`)
4. After validating `purpose`, add validation guards:
   - `use_vllm == "true"` and `purpose != "multi"` → stderr `"Error: --vllm is currently only supported for 'multi'. Use: bin/run-model multi --vllm"` and `exit 1`.
   - `use_vllm == "true"` and `cli_mode == "true"` → stderr `"Error: --cli is not supported with --vllm."` and `exit 1`.
   - `download_only == "true"` and `use_vllm != "true"` → stderr `"Error: --download-only is only supported with --vllm."` and `exit 1`.
5. At the top of `if [[ "${purpose}" == "multi" ]]; then`, add `if [[ "${use_vllm}" == "true" ]]; then ... fi`:
   - `port="${port:-${PORT:-8080}}"`; `alias_name="jzaleski/multi"`; `vllm_ctx_size="auto"`; if `[[ "${ctx_size_set}" == "true" ]]`, `vllm_ctx_size="${ctx_size}"`.
   - Normalize dual-stack host: if `[[ "${host}" == "0.0.0.0,::" || "${host}" == "::,0.0.0.0" ]]`, print `"Notice: normalizing HOST='${host}' to '::' for vLLM dual-stack bind." >&2` and set `host="::"`.
   - Resolve `vllm_model="${model:-"primitive-ai/Qwen4-35B-A3B-NVFP4A16"}"`. Determine `is_local_model`: true if `vllm_model` starts with `/`, `./`, `../`, `~`, or `[[ -d "${vllm_model}" ]]`.
     - If local: `local_model_dir="${vllm_model/#\~/$HOME}"`; if `download_only == "true"`, error & exit `1`; if `dry_run != "true"` and `[[ ! -d "${local_model_dir}" ]]`, error & exit `1`.
     - If HF repo: `local_model_dir="${MODELS_DIR}/${vllm_model}"`; `sentinel="${local_model_dir}/.download-complete"`. When `dry_run != "true"` and (`download_only == "true"` or `[[ ! -f "${sentinel}" ]]`): verify `HF_BIN` is executable/on PATH (else stderr directing to `bin/configure-python` / `pip install -r requirements.txt` and `exit 1`), run `"${HF_BIN}" download "${vllm_model}" --local-dir "${local_model_dir}"`, and `touch "${sentinel}"` on success. If `download_only == "true"`, `exit 0`.
   - Set `vllm_use_rust_frontend="${VLLM_USE_RUST_FRONTEND:-"1"}"` and `vllm_engine_ready_timeout_s="${VLLM_ENGINE_READY_TIMEOUT_S:-"1800"}"`.
   - Build `cmd_args` with exact flags from spec.
   - If `dry_run == "true"`: print `VLLM_USE_RUST_FRONTEND=${vllm_use_rust_frontend} VLLM_ENGINE_READY_TIMEOUT_S=${vllm_engine_ready_timeout_s} "${VLLM_BIN}" "${cmd_args[@]}" "${extra_args[@]}"` and `exit 0`.
   - Verify `VLLM_BIN` exists/is executable (else stderr directing to `EXTENDED_BOOTSTRAP=true bin/configure-vllm` and `exit 1`).
   - `VLLM_USE_RUST_FRONTEND="${vllm_use_rust_frontend}" VLLM_ENGINE_READY_TIMEOUT_S="${vllm_engine_ready_timeout_s}" exec "${VLLM_BIN}" "${cmd_args[@]}" "${extra_args[@]}"`.

- [ ] **Step 4: Run all test suites to verify pass and zero regressions**

Run:
```bash
bash -n bin/run-model bin/configure-vllm bin/bootstrap tests/test_vllm.sh
bash tests/test_vllm.sh
bash tests/test_run_model.sh
bash tests/test_opencode_wrapper.sh
python3 -m unittest discover -s tests
```
Expected: ALL PASS with 0 failures.

- [ ] **Step 5: Commit**

```bash
git add bin/run-model tests/test_vllm.sh
git -c user.name="Jonathan W. Zaleski" -c user.email="JonathanZaleski@gmail.com" commit -m "feat(run-model): add --vllm backend for multi (Qwen4-35B-A3B NVFP4A16)"
```

---

## Parallel Dispatch Analysis

### Batch 1 (independent — dispatch together):
- **Task 1 (`skills/coder`)**: `requirements.txt`, `bin/bootstrap`, `bin/configure-vllm`, `tests/test_vllm.sh` (Section 1)
- **Task 2 (`skills/coder` doc-worker)**: `README.md`, `AGENTS.md`
  Rationale: Zero file overlap and zero cross-dependencies; both work directly from the approved spec.

### Batch 2 (depends on Batch 1):
- **Task 3 (`skills/coder`)**: `bin/run-model`, `tests/test_vllm.sh` (Section 2)
  Rationale: Appends Section 2 to `tests/test_vllm.sh` created in Task 1 and runs the full combined test suite alongside `tests/test_run_model.sh`.
