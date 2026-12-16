# Design: macOS Apple Silicon vLLM Support (`vllm-metal`) & Modular `run-model` Backends

- **Date:** 2026-12-16
- **Branch:** `vllm-macos-support`
- **Status:** Draft — awaiting user review

---

## 1. Intent & Why

This repository recently added `vllm` serving support on Linux/CUDA (DGX Spark GB10) via `bin/configure-vllm` and `bin/run-model multi --vllm`, serving `primitive-ai/Qwen4-35B-A3B-NVFP4A16` under the `jzaleski/multi` alias.

The goal of this change is to extend that exact same user-facing workflow to macOS on Apple Silicon (e.g., Apple M5 Max with 128 GB unified memory) using a Q4-class Qwen4-35B-A3B checkpoint (`mlx-community/Qwen4-35B-A3B-oQ4e-mtp`, ~35.2 GB), while:

1. **Preserving complete public CLI parity:** Users only pass `--vllm` (`bin/run-model multi --vllm`) on either platform; OS-specific model defaults and `vllm serve` flag tuning are resolved automatically.
2. **Building `vllm-metal` from source (no Homebrew):** Mirroring `bin/configure-llama-dot-cpp`, so re-running `EXTENDED_BOOTSTRAP=true bin/configure-vllm` tracks fast-moving upstream `vllm-project/vllm-metal` commits (where Qwen4 paged-QSA >2K context landed on Dec 16, 2026, and vision/MTP follow-ups are actively in flight).
3. **Keeping a single global default Python via pyenv:** Downgrading `.default-python-version` from `3.14.3` to `3.12.16` so one global Python satisfies `vllm-metal`'s `requires-python = ">=3.12,<3.14"` constraint, Linux `vllm` wheels, and `requirements.txt`.
4. **Decomposing `bin/run-model` by backend:** Splitting the 1,031-line monolith into a clean CLI orchestrator (`bin/run-model`) plus dedicated backend runner modules under `lib/` (`lib/run-model-llama-dot-cpp.sh`, `lib/run-model-vllm.sh`, `lib/run-model-whisper.sh`).

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- Support `EXTENDED_BOOTSTRAP=true bin/configure-vllm` on Apple Silicon macOS (`Darwin` + `arm64`) by cloning/updating `vllm-project/vllm-metal`, installing its paired upstream `vllm` macOS arm64 core wheel + editable `vllm-metal[build]` + Torch pins into `~/.local/share/vllm/venv`, compiling native Metal/NAX shaders (`python -m vllm_metal.metal.build`), and symlinking `~/.local/bin/vllm`.
- Support `bin/run-model multi --vllm` on Apple Silicon macOS with `mlx-community/Qwen4-35B-A3B-oQ4e-mtp`, automatic download of Qwen4's chat template (`Qwen/Qwen4-35B-A3B`'s `tokenizer-compat/chat_template.jinja`), and shared `vllm serve` CLI semantics (`--served-model-name jzaleski/multi`, `--host` with dual-stack normalization, `--port`, `--max-model-len`, `--gpu-memory-utilization`, `--enable-auto-tool-choice`, tool/reasoning parsers, `--download-only`, `--dry-run`, `-- <extra args>`).
- Downgrade `.default-python-version` to `3.12.16` and have `bin/configure-vllm` automatically detect and recreate an existing venv when its Python `major.minor` no longer matches the active global Python (enabling clean migration from 3.14 → 3.12 on both macOS and the Linux Spark host).
- Refactor `bin/run-model` into a thin CLI/validation orchestrator delegating to `lib/run-model-llama-dot-cpp.sh`, `lib/run-model-vllm.sh`, and `lib/run-model-whisper.sh` with zero regressions to existing `text`, `multi` (llama.cpp), `multi --vllm` (Linux), or `transcription` behavior.
- Maintain comprehensive offline stub-based tests for both Linux and macOS paths in `tests/test_vllm.sh` alongside `tests/test_run_model.sh`.
- Keep `README.md` and `AGENTS.md` updated with macOS vLLM behavior, Python version, and project structure.

### Non-Goals
- Adding `--vllm` support for `text` (Mistral Small 3.2 24B) or `transcription` (Whisper).
- Implementing Qwen4 vision input or Qwen4 MTP speculative decoding inside `vllm-metal` itself (upstream `vllm-project/vllm-metal#1485` tracks those; `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` already includes the vision encoder and MTP weights on disk so enabling them later requires only re-running `configure-vllm` and updating flags).
- Intel (`x86_64`) macOS vLLM support (skipped gracefully with zero side effects in `bin/configure-vllm`, rejected with a clear error in `bin/run-model multi --vllm`).

### Anti-Goals
- Introducing Homebrew taps/formulas for `vllm-metal` or adding a separate `uv`-managed Python runtime alongside pyenv.
- Breaking Linux/Spark `bin/configure-vllm` or `bin/run-model multi --vllm` flags, defaults, or `--resolve-spec` behavior.
- Polluting `bin/` with internal helper executables that clutter user-facing CLI discovery.
- Leaving `bin/configure-vllm --dry-run` or skipped-gate invocations with filesystem or network side effects.

---

## 3. Constraints

- **Hardware & OS:** macOS 15+ on Apple Silicon (`arm64`) with full Xcode and Metal toolchain (`xcrun -sdk macosx metal`, macOS SDK 26.2+ for M5 NAX shader compilation). This host is an Apple M5 Max (128 GB unified memory, macOS 27.2.1) with `/Applications/Xcode.app` and `xcrun metal` present.
- **Python version:** `vllm-metal/pyproject.toml` declares `requires-python = ">=3.12,<3.14"`. Linux `bin/configure-vllm` continues to accept `>=3.11,<3.15`; Darwin requires `>=3.12,<3.14` and native `arm64` Python. `.default-python-version` is set to `3.12.16`.
- **Model format on `vllm-metal`:** `vllm-metal` only loads MLX-VLM-layout Qwen4 checkpoints (`mlx-community/Qwen4-35B-A3B-oQ4e-mtp`, ~35.2 GB). Standard `mlx-lm` checkpoints (`mlx-community/Qwen4-35B-A3B-4bit`) and GGUF Qwen4 files do not load in `vllm-metal`.
- **Current upstream `vllm-metal` Qwen4 boundaries (as of 2026-12-16):**
  - Paged QSA >2,051-token context merged into `vllm-metal` `main` (PR `#1585`, commit `89e83d2`).
  - Text-only for now (image input is planned PR 6 in `#1485`); prefix caching and MTP speculative decoding are unsupported for Qwen4 on `vllm-metal` today.
  - Paired upstream core is `vllm` `v0.35.0` (read dynamically from `.github/vllm-release-tag.commit`), which predates `vllm#71659`'s `qwen4` tool/reasoning parsers; `qwen3_coder` and `qwen3` are the compatible parsers on `v0.35.0`.
  - `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` omits a Jinja chat template, so `--chat-template` pointing to `Qwen/Qwen4-35B-A3B`'s `tokenizer-compat/chat_template.jinja` is required for `/v1/chat/completions`.
- **Repo conventions:** Bash scripts use `#!/usr/bin/env bash`, `set -e;`, quoted variable expansions `"${VAR:-default}"`, and repo-root-relative path resolution. Zero external OpenCode plugin dependencies.

---

## 4. Approaches Considered

| Approach | Summary | Tradeoffs | Verdict |
|---|---|---|---|
| **1. Source-built `vllm-metal` + single global Python `3.12.16` + modular `lib/` runners** | Build `vllm-metal` from `main` into `~/.local/share/vllm/venv` using pyenv's global `3.12.16`; OS-aware `lib/run-model-vllm.sh` serves `oQ4e-mtp` on Darwin and `NVFP4A16` on Linux behind the same `--vllm` flag. | **Pros:** True `vllm serve` CLI/API parity with Spark; fast upstream tracking without Homebrew; single global Python; `oQ4e-mtp` already contains vision + MTP weights for future upstream upgrades. **Cons:** Qwen4 under `--vllm` on macOS is text-only without MTP until upstream `vllm-metal` merges them (meanwhile `llama-server` without `--vllm` still provides vision + MTP); requires recreating the Spark venv when downgrading Spark to 3.12. | **Selected** |
| **2. Source-built `vllm-metal` keeping global Python `3.14.3` via `uv`** | Same `vllm-metal` source build, but use `uv venv --python 3.12` only for `~/.local/share/vllm/venv`. | **Pros:** Leaves `.default-python-version` at `3.14.3`. **Cons:** Introduces a `uv` dependency on macOS and silently maintains a second Python runtime outside pyenv. | Rejected |
| **3. Back `--vllm` on macOS with another MLX server (e.g., `oMLX`)** | Install and wrap an MLX-native server behind `bin/run-model multi --vllm` on Darwin for immediate Qwen4 vision + MTP. | **Pros:** Vision + MTP work on Apple Silicon today. **Cons:** Breaks `vllm serve` argument/flag/pass-through parity with Spark and makes `--vllm` misleading. | Rejected |

---

## 5. Architecture, Components & Data Flow

### 5.1 Repository Layout Changes

```
.
├── .default-python-version               # Updated: 3.14.3 -> 3.12.16
├── bin/
│   ├── configure-vllm                    # Extended: Linux CUDA (existing) + Darwin arm64 source build of vllm-metal
│   └── run-model                         # Refactored: CLI parsing, shared helpers, validation, backend dispatch
├── lib/
│   ├── run-model-llama-dot-cpp.sh        # Extracted: llama-server / llama-cli backend (text & multi GGUF)
│   ├── run-model-vllm.sh                 # Extracted + extended: vLLM backend (Linux CUDA + Darwin Metal)
│   ├── run-model-whisper.sh              # Extracted: persistent Whisper HTTP server backend (transcription)
│   └── whisper_server.py                 # Unchanged
├── tests/
│   ├── test_run_model.sh                 # Existing 59-assertion CLI suite (must pass unchanged)
│   └── test_vllm.sh                      # Extended: Linux + Darwin configure-vllm and run-model multi --vllm coverage
├── AGENTS.md                             # Updated: macOS vLLM docs, Python 3.12.16, lib/ structure
└── README.md                             # Updated: macOS vLLM docs, Python 3.12.16, lib/ structure
```

### 5.2 `bin/run-model` & `lib/run-model-*.sh` Orchestration

`bin/run-model` remains the sole public executable in `bin/`:
1. Resolves `repo_root`, `MODELS_DIR`, and shared helpers (`find_binary`, `find_python`, `require_model`, `require_split_model`).
2. Parses all CLI arguments and env defaults (`HOST`, `PORT`, `MODEL`, `CTX_SIZE`, `GPU_MEMORY_UTILIZATION`, `N_GPU_LAYERS`, `THREADS`, `DEVICE`, `LOAD_MODE`, etc.) into shell variables and `extra_args=()`.
3. Runs cross-cutting validation (`purpose`, `--vllm` only with `multi`, `--cli` incompatible with `--vllm`, `--download-only` requires `--vllm`, `quantization` in `2|3|4|5|6|8`).
4. Sources the selected backend script and invokes its entrypoint function:
   - `purpose == "transcription"` → `source "${repo_root}/lib/run-model-whisper.sh"; run_whisper_backend;`
   - `purpose == "multi" && use_vllm == "true"` → `source "${repo_root}/lib/run-model-vllm.sh"; run_vllm_backend;`
   - `purpose == "text" || purpose == "multi"` → `source "${repo_root}/lib/run-model-llama-dot-cpp.sh"; run_llama_dot_cpp_backend;`

Sourcing (rather than re-`exec`-ing a subprocess with re-encoded flags) preserves exact array quoting for `extra_args[@]` and JSON arguments while cleanly isolating each backend in its own file, and each backend still ends with `exec` directly into the target server binary.

### 5.3 `bin/configure-vllm` Control Flow (Linux + Darwin)

```
bin/configure-vllm [--help | --dry-run | --resolve-spec]
  │
  ├── --resolve-spec ──▶ Linux wheel spec resolver (unchanged; works offline from any host)
  │
  ├── Gate 1: OS check (VLLM_UNAME_S / uname -s)
  │     └── neither Linux nor Darwin ──▶ print skip notice, exit 0 (zero side effects)
  │
  ├── Gate 2: EXTENDED_BOOTSTRAP check
  │     └── empty/unset ──▶ print skip notice, exit 0 (zero side effects)
  │
  ├── Branch: Linux
  │     ├── Source cuda.bash → Gate 3: CUDA availability (VLLM_FORCE_CUDA / nvcc / nvidia-smi)
  │     ├── Source pyenv (PATH-only on --dry-run) → validate Python >=3.11, <3.15
  │     ├── Normalize VLLM_VENV_DIR; --dry-run prints plan & exits 0
  │     ├── Ensure venv (recreate if Python major.minor mismatches target Python)
  │     ├── Resolve stable/nightly wheel → pip install --upgrade
  │     ├── Optional FlashInfer kernel preload (non-fatal)
  │     └── Symlink ~/.local/bin/vllm -> ${VLLM_VENV_DIR}/bin/vllm
  │
  └── Branch: Darwin
        ├── Gate 3: arch check (VLLM_UNAME_M / uname -m == arm64; else skip & exit 0, zero side effects)
        ├── Source pyenv (PATH-only on --dry-run) → validate Python >=3.12, <3.14 & native arm64
        ├── Normalize VLLM_VENV_DIR & VLLM_METAL_DIR; --dry-run prints plan & exits 0
        ├── Verify git & cmake present; configure .jzaleskirc in ~/.bashrc & ~/.zshrc
        ├── Clone or fast-forward update VLLM_METAL_REPO_URL (branch VLLM_METAL_BRANCH) at VLLM_METAL_DIR
        ├── Read & validate paired vLLM release tag from ${VLLM_METAL_DIR}/.github/vllm-release-tag.commit
        │     └── Build macOS arm64 core wheel URL (overridable via VLLM_WHEEL_URL):
        │         https://github.com/vllm-project/vllm/releases/download/<tag>/vllm-<ver>%2Bcpu-cp38-abi3-macosx_11_0_arm64.whl
        ├── Ensure venv (recreate if Python major.minor mismatches target Python) → upgrade pip
        ├── Install in upstream order:
        │     1. pip install --upgrade <vllm_core_url>
        │     2. pip install --upgrade -e "${VLLM_METAL_DIR}[build]"
        │     3. pip install --upgrade -r "${VLLM_METAL_DIR}/vllm_metal/requirements-torch.txt" (if present)
        ├── Verify Metal toolchain (probe xcrun -sdk macosx metal; download MetalToolchain if missing)
        │   and build native Metal/NAX artifacts (unless VLLM_SKIP_METAL_BUILD=true):
        │     MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-15.0}"
        │     python -c "from vllm_metal.metal.build import require_nax_sdk; require_nax_sdk()"
        │     python -m vllm_metal.metal.build
        └── Symlink ~/.local/bin/vllm -> ${VLLM_VENV_DIR}/bin/vllm & print version
```

**New Darwin-relevant environment variables in `bin/configure-vllm`:**
- `VLLM_METAL_DIR` (default: `$HOME/src/vllm-project/vllm-metal`)
- `VLLM_METAL_REPO_URL` (default: `https://github.com/vllm-project/vllm-metal.git`)
- `VLLM_METAL_BRANCH` (default: `main`)
- `MACOSX_DEPLOYMENT_TARGET` (default: `15.0`)
- `VLLM_SKIP_METAL_BUILD` (default: unset; set `"true"` to skip Metal shader build, useful for offline/stub testing)

### 5.4 `lib/run-model-vllm.sh` Profile Parity Matrix

OS detection uses `vllm_os="${VLLM_UNAME_S:-"$(uname -s 2>/dev/null || echo "unknown")"}"` and `vllm_arch="${VLLM_UNAME_M:-"$(uname -m 2>/dev/null || echo "unknown")"}"`.

| Concern | Linux / CUDA (Spark) | macOS / Apple Silicon (`vllm-metal`) |
|---|---|---|
| Hardware gate | (unchanged) | Rejects non-`arm64` with exit 1 |
| Default HF model | `primitive-ai/Qwen4-35B-A3B-NVFP4A16` | `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` |
| Download & sentinel | `hf download <repo> --local-dir <dir>` → `.download-complete` | Same, plus for default model auto-downloads `Qwen/Qwen4-35B-A3B` `tokenizer-compat/chat_template.jinja` into `<dir>` before touching `.download-complete` (and re-fetches if sentinel exists without the template) |
| Fail-fast check | Missing `vllm` fails before `hf download` (except `--download-only`) | Identical |
| Dual-stack `HOST` | `0.0.0.0,::` / `::,0.0.0.0` → `::` with stderr notice | Identical |
| Shared `vllm serve` flags | `--served-model-name jzaleski/multi`, `--host`, `--port`, `--trust-remote-code`, `--tensor-parallel-size 1`, `--max-model-len` (65536), `--gpu-memory-utilization` (0.60), `--enable-auto-tool-choice` | Identical |
| Tool / reasoning parsers | `qwen4` / `qwen4` (overridable via `VLLM_TOOL_CALL_PARSER` / `VLLM_REASONING_PARSER`) | `qwen3_coder` / `qwen3` (overridable via `VLLM_TOOL_CALL_PARSER` / `VLLM_REASONING_PARSER`) |
| Chat template | Built into checkpoint | `--chat-template <dir>/tokenizer-compat/chat_template.jinja` for default model (or `VLLM_CHAT_TEMPLATE` if set; auto-detected if present in custom local model dir) |
| Linux/CUDA-only flags | `--enable-prefix-caching`, `--disable-flashinfer-autotune`, `--kv-cache-dtype nvfp4`, `--attention-config.indexer_kv_dtype fp8`, `--quantization-config` (INT4 `lm_head`), `--speculative-config` (MTP-4) | Omitted (not supported for Qwen4 on `vllm-metal` today) |
| Runtime env vars | `VLLM_USE_RUST_FRONTEND=${VLLM_USE_RUST_FRONTEND:-1}`, `VLLM_ENGINE_READY_TIMEOUT_S=${VLLM_ENGINE_READY_TIMEOUT_S:-1800}` | `VLLM_ENGINE_READY_TIMEOUT_S=${VLLM_ENGINE_READY_TIMEOUT_S:-1800}` (and `VLLM_USE_RUST_FRONTEND` forwarded only if explicitly set) |

### 5.5 Model Cache Layout (`$MODELS_DIR`)

Every model continues to live under `${MODELS_DIR}/<hf-namespace>/<model-name>` (default `~/.cache/models`), guaranteeing zero filesystem collisions across backends and platforms:

```
~/.cache/models/
├── unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF/UD-Q<n>_K_XL/...  # text (llama.cpp)
├── unsloth/Qwen4-35B-A3B-GGUF/UD-Q<n>_K_XL/...                        # multi (llama.cpp)
├── primitive-ai/Qwen4-35B-A3B-NVFP4A16/                               # multi --vllm (Linux/CUDA)
│   └── .download-complete
└── mlx-community/Qwen4-35B-A3B-oQ4e-mtp/                              # multi --vllm (macOS/Metal)
    ├── tokenizer-compat/chat_template.jinja                           # fetched from Qwen/Qwen4-35B-A3B
    └── .download-complete
```

Because `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` does not ship a `tokenizer-compat/` directory, placing the fetched chat template inside its checkpoint directory keeps it co-located with the checkpoint without colliding with either the checkpoint's own files or any separate `Qwen/Qwen4-35B-A3B` cache directory.

---

## 6. Error Handling & Testing Approach

### Error Handling
- **Missing prerequisites:** Clear stderr messages with actionable fixes (`bin/configure-python`, `EXTENDED_BOOTSTRAP=true bin/configure-vllm`, `brew install cmake`, Xcode Metal toolchain).
- **Python mismatch:**
  - `bin/configure-vllm` validates `>=3.11,<3.15` on Linux and `>=3.12,<3.14` + native `arm64` on Darwin, failing fast with exit 1 and pointing to `bin/configure-python`.
  - If an existing `${VLLM_VENV_DIR}` was built with a different Python `major.minor` (e.g., 3.14 → 3.12 migration), `bin/configure-vllm` logs a clear notice, removes the stale venv, and recreates it cleanly with the new interpreter.
- **Partial downloads:** Neither model download nor chat-template download writes `.download-complete` unless all required `hf download` steps succeed.
- **Zero-side-effect guarantees:** `--dry-run`, unset `EXTENDED_BOOTSTRAP`, non-`arm64` Darwin, and unsupported OSes exit 0 without touching `~/.bashrc`, `~/.zshrc`, `~/.local/share/vllm`, `~/.local/bin`, or `~/src/vllm-project`.

### Testing Approach
1. **Unit & CLI harnesses (offline, zero network):**
   - `bash tests/test_run_model.sh` — all existing 59+ assertions pass untouched after the `lib/run-model-*.sh` split.
   - `bash tests/test_vllm.sh` — expanded to cover:
     - All existing Linux `configure-vllm` (`--help`, gates, `--dry-run`, Python validation, `--resolve-spec` fixtures) and Linux `run-model multi --vllm` tests (explicitly pinned with `VLLM_UNAME_S=Linux` so they pass identically on macOS and Linux).
     - New Darwin `configure-vllm` tests: `EXTENDED_BOOTSTRAP=""` zero-side-effect skip, `VLLM_UNAME_M=x86_64` zero-side-effect skip, unsupported OS skip, `arm64` `--dry-run` plan + zero side effects, Python 3.14 and 3.11 rejection on Darwin, tilde/relative `VLLM_METAL_DIR` resolution, and stubbed end-to-end source-build & venv Python-mismatch recreation test!
     - New Darwin `run-model multi --vllm` tests (`VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64`): default `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` + `--chat-template` + `qwen3_coder`/`qwen3` parsers + omission of CUDA-only flags, dual-stack `HOST` normalization, CLI & env overrides (`VLLM_TOOL_CALL_PARSER`, `VLLM_REASONING_PARSER`, `VLLM_CHAT_TEMPLATE`), custom local model path behavior, stubbed `hf` two-step download (model + chat template) & sentinel lifecycle, `--download-only`, fail-fast missing `vllm`, and non-`arm64` rejection.
   - `bash tests/test_opencode_wrapper.sh` and `python3 -m unittest discover -s tests` — full regression check.
2. **Real host smoke verification (post-implementation, on this M5 Max):**
   - Optionally run `bin/configure-python` (3.12.16) and `EXTENDED_BOOTSTRAP=true bin/configure-vllm` on this Mac if requested by the user (note: installing Python 3.12.16 / building `vllm-metal` mutates `$HOME`, so we will confirm before running live host bootstrap commands or keep automated verification strictly isolated in temp dirs unless requested).

---

## 7. What Was Decided vs. Author's Calls

### Explicitly Decided with User
- **Approach 1:** Source-built `vllm-metal` (no Homebrew), gated by `EXTENDED_BOOTSTRAP=true`, single global Python (`3.12.16` in `.default-python-version`), complete `--vllm` public interface parity between Linux Spark and macOS.
- **Modularization:** Split `bin/run-model` into an orchestrator plus per-backend modules.
- **Upstream Qwen4 gap accepted:** Qwen4 on `vllm-metal` runs text-only without MTP/prefix-caching until upstream merges them; `oQ4e-mtp` already includes those weights on disk.

### Author's Calls (Settled for Builder Clarity)
- **Backend file locations & names:** `lib/run-model-llama-dot-cpp.sh`, `lib/run-model-vllm.sh`, and `lib/run-model-whisper.sh` (sourced by `bin/run-model`) to match `lib/whisper_server.py` and keep `bin/` purely user-facing.
- **Source checkout directory:** `~/src/vllm-project/vllm-metal` (matching `~/src/ggml-org/llama.cpp` in `bin/configure-llama-dot-cpp`), overrideable via `VLLM_METAL_DIR`.
- **Automatic venv recreation on Python `major.minor` mismatch:** Implemented in `bin/configure-vllm` for both Linux and Darwin so downgrading Spark from 3.14 → 3.12 is seamless when re-running `configure-vllm`.
- **Chat template handling:** Auto-downloaded via `hf download Qwen/Qwen4-35B-A3B tokenizer-compat/chat_template.jinja --local-dir <model_dir>` alongside the default Darwin checkpoint, overridable via `VLLM_CHAT_TEMPLATE`.
- **Parser & frontend env escape hatches:** `VLLM_TOOL_CALL_PARSER` and `VLLM_REASONING_PARSER` allow instant switching to `qwen4` once `vllm-metal` upgrades past vLLM `0.35.0`; `VLLM_USE_RUST_FRONTEND` defaults to `1` on Linux and is left unset (passthrough if set) on Darwin.
- **Exact Python patch pin:** `3.12.16` (latest 3.12 release available in pyenv).
