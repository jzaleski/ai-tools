# Design: Apple Silicon Keyless oMLX Backend (`--omlx`) & `EXTENDED_BOOTSTRAP` Parity

- **Date:** 2026-12-25
- **Branch:** `feat/omlx-and-api-keys`
- **Status:** Approved

---

## 1. Intent & Why

[`rmurdough/agentic-tooling`](https://github.com/rmurdough/agentic-tooling) demonstrated a compelling Apple Silicon runtime for Qwen4-35B-A3B via **[oMLX](https://github.com/jundot/omlx)**: serving `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` natively with Lightning MTP speculative decoding, tiered RAM + paged SSD KV caching, vision support, and a configurable thinking-budget loop guard (`thinking_budget_tokens`) — capabilities that `vllm-metal` currently lacks for Qwen4 on macOS (pending upstream `vllm-metal#1485`).

The goal of this design is to fold oMLX natively into `ai-tools` as a keyless drop-in alongside the existing `llama.cpp` and `vllm` workflows:

- Add `bin/configure-omlx` behind `EXTENDED_BOOTSTRAP=true` to build `jundot/omlx` from source (symlinked to `~/.local/bin/omlx`) on Apple Silicon macOS while cleanly no-oping on Linux, and remove redundant Homebrew `llama.cpp` from `bin/install-dependencies` so all three inference engines (`llama.cpp`, `vllm`, `omlx`) are uniformly gated behind `EXTENDED_BOOTSTRAP=true`.
- Add `--omlx` to `bin/run-model medium --omlx` as a drop-in replacement on port `8080` serving under the `jzaleski/medium` alias, sharing the existing `${MODELS_DIR}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp` download directory with `medium --vllm`, and exposing applicable customization flags.
- **Keep the entire stack keyless for clients:** Do not introduce API-key auth to `llama-server`, `vllm`, `whisper`, `opencode.json`, or `bin/test-model`. On loopback (`127.0.0.1`), `omlx serve` runs without any API key; when `HOST` is non-loopback (`0.0.0.0`, `0.0.0.0,::`, etc.), `lib/run-model-omlx.sh` configures oMLX's `auth.allow_unauthenticated_inference: true` in `${OMLX_HOME}/settings.json` with a throwaway ephemeral server key (unless the user explicitly provides `OMLX_API_KEY` or `-- --api-key`), satisfying oMLX's non-loopback startup validator while keeping `/v1/*` inference 100% keyless for OpenCode, `curl`, and `bin/test-model`.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- **Source-built `omlx` bootstrap (`bin/configure-omlx`) & consistent `EXTENDED_BOOTSTRAP` gating:** Guarded by `EXTENDED_BOOTSTRAP=true`, `Darwin` + `arm64` only (clean zero-side-effect no-op on Linux and Intel macOS). Clones/updates `https://github.com/jundot/omlx.git` to `~/src/jundot/omlx`, builds an isolated Python venv at `~/.local/share/omlx/venv`, compiles native custom Metal kernels when Xcode's Metal toolchain is present, and symlinks `~/.local/bin/omlx`. Also remove `llama.cpp` from `bin/install-dependencies` so Homebrew base dependencies stay lightweight and all three inference backends (`llama.cpp`, `vllm`, `omlx`) are consistently opted into via `EXTENDED_BOOTSTRAP=true`.
- **Actionable missing-binary remediation across all backends:** Every `lib/run-model-*.sh` backend verifies its required runtime/binary (`llama-server`/`llama-cli`, `vllm`, `omlx`, `python`/Whisper) and emits a clear error with the exact setup command to fix it (`EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp`, `EXTENDED_BOOTSTRAP=true bin/configure-vllm`, `EXTENDED_BOOTSTRAP=true bin/configure-omlx`, `bin/configure-python`).
- **Drop-in `bin/run-model medium --omlx`:** Uses `lib/run-model-omlx.sh` and `lib/models/medium.sh` to serve `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` in the foreground (`exec omlx serve`) on `HOST:8080` under model alias `jzaleski/medium`, with paged SSD KV cache, `8GB` hot cache, Qwen4 sampling defaults, Lightning MTP speculative decoding, and a `12288`-token thinking-budget loop guard, all customizable via CLI flags and env vars.
- **Keyless loopback & keyless LAN inference:** Loopback binds pass no `--api-key`; non-loopback binds (`0.0.0.0`, `0.0.0.0,::`, etc., including `--host`/`-H` passed in `extra_args`) automatically enable `auth.allow_unauthenticated_inference: true` in `${OMLX_HOME}/settings.json` and pass an ephemeral server key so clients require no API key on either localhost or LAN.
- **Shared model storage & 3-backend coexistence:** Reuses `${MODELS_DIR}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (and `.download-complete` sentinel) with `medium --vllm` so switching between `medium`, `medium --vllm`, and `medium --omlx` (or running all three side-by-side on separate ports) has zero collisions or re-downloads.
- **Comprehensive offline tests & docs:** Update `tests/test_run_model.sh`, add `tests/test_omlx.sh` (including 3-backend coexistence, path traversal, and relative `-m` tests), and update `README.md` and `AGENTS.md`.

### Non-Goals
- Adding API-key authentication to `llama-server`, `vllm serve`, `lib/whisper_server.py`, `bin/test-model`, or `home/.config/opencode/opencode.json`.
- Adding `--omlx` support for `high`, `low`, `text`, or `transcription` in this iteration (though `PROFILE_BACKENDS` in `lib/models/*.sh` keeps the extension point clean).
- Managing oMLX as a Homebrew formula (`jundot/omlx/omlx`) or background daemon/pidfile lifecycle (`omlx start`, `--daemon`, `--stop`); `bin/run-model` always `exec`s a foreground server process.
- Modifying `home/.config/opencode/opencode.json` context limits (`65536`) or model IDs (`jzaleski/*`).

### Anti-Goals
- Requiring users to manage or export API keys across servers, `.jzaleskirc-overrides`, or `opencode.json`.
- Letting `omlx` scan `${MODELS_DIR}` directly (would expose unrelated `unsloth/*` GGUF directories as models).
- Allowing `..` traversal in HF repo IDs (`-m org/../../etc`) or creating broken relative symlinks for `-m ./local-dir`.

---

## 3. Constraints

- **Platform & Hardware (oMLX):** macOS 15.0+ (Sequoia) on Apple Silicon (`arm64`) only. `bin/configure-omlx` must no-op cleanly (`exit 0`) on Linux and non-`arm64` macOS without modifying shell init scripts or `~/.local`.
- **Python compatibility (oMLX):** `jundot/omlx` `pyproject.toml` specifies `requires-python = ">=3.11,<3.14"`. The repo's `.default-python-version` is `3.12.16`, which satisfies this without any Python version change.
- **Native Metal kernels (`omlx`):** Fast Qwen4/GLM inference requires Xcode with the Metal toolchain (`xcrun -sdk macosx metal`). If only Command Line Tools are installed, `configure-omlx` warns clearly and installs `omlx` without custom kernels rather than failing bootstrap.
- **oMLX CLI, `settings.json`, and `model_settings.json` schema:**
  - `omlx serve` supports `--base-path`, `--model-dir`, `--host` (comma-separated hosts including `0.0.0.0,::`), `--port`, `--paged-ssd-cache-dir`, `--hot-cache-max-size`, `--no-cache`, and `--api-key`.
  - Per-model aliases (`"model_alias": "jzaleski/medium"`), `"max_context_window"`, sampling parameters, `"mtp_enabled"`, `"thinking_budget_enabled"`, `"thinking_budget_tokens"`, `"enable_thinking"`, `"chat_template_kwargs"`, and `"trust_remote_code"` live in `<base-path>/model_settings.json` (`version: 4`).
  - `omlx/utils/network.py` (`network_auth_error`) allows keyless startup on loopback (`127.0.0.1`, `localhost`, `::1`), while non-loopback binds require `settings.auth.api_key` (or `--api-key`) and `skip_api_key_verification: false`. Setting `auth.allow_unauthenticated_inference: true` in `<base-path>/settings.json` lets all `/v1/*` inference endpoints serve unauthenticated requests (`verify_inference_api_key` in `omlx/server.py`).
- **Repo conventions:** Bash scripts use `#!/usr/bin/env bash`, `set -e;`, quoted expansions `"${VAR:-default}"`, and repo-root-relative paths. Zero external OpenCode plugin dependencies.

---

## 4. Architecture, Components & Data Flow

### 4.1 Repository Layout Changes

```
.
├── bin/
│   ├── bootstrap                     # Updated: adds configure-omlx after configure-vllm
│   ├── configure-omlx                # New: Darwin arm64 source build of jundot/omlx (EXTENDED_BOOTSTRAP=true)
│   ├── install-dependencies          # Updated: removes redundant Homebrew llama.cpp formula
│   └── run-model                     # Updated: --omlx, --admin/--no-admin, --thinking-budget, --hot-cache-max-size, --paged-ssd-cache-dir, --no-cache
├── lib/
│   ├── models/
│   │   └── medium.sh                 # Updated: adds omlx to PROFILE_BACKENDS + profile_resolve_omlx / profile_apply_omlx_defaults
│   ├── run-model-llama-dot-cpp.sh    # Updated: actionable configure-llama-dot-cpp missing-binary remediation
│   └── run-model-omlx.sh             # New: model staging/validation, keyless non-loopback settings.json, model_settings.json merge, exec omlx serve
├── tests/
│   ├── test_omlx.sh                  # New: offline stub tests for bin/configure-omlx, bin/run-model medium --omlx, keyless LAN, path safety, 3-backend coexistence
│   └── test_run_model.sh             # Updated: --omlx CLI validation & configure-llama-dot-cpp remediation tests
├── AGENTS.md                         # Updated: documents configure-omlx, --omlx, install-dependencies cleanup
└── README.md                         # Updated: documents configure-omlx, --omlx, side-by-side comparison, install-dependencies cleanup
```

### 4.2 `bin/configure-omlx` Control Flow

Mirrors `bin/configure-vllm` and `bin/configure-llama-dot-cpp`:
- Gate 1 (`OMLX_UNAME_S` / `uname -s != Darwin`), Gate 2 (`EXTENDED_BOOTSTRAP` empty), Gate 3 (`OMLX_UNAME_M` / `uname -m != arm64`) all skip with exit `0` and zero side effects.
- Sources pyenv (PATH-only on `--dry-run`), validates Python `>= 3.11, < 3.14` (`arm64`), clones/pulls `jundot/omlx` (`~/src/jundot/omlx`), builds isolated venv `~/.local/share/omlx/venv` (recreating on Python `major.minor` mismatch), installs editable `omlx`, compiles custom Metal kernels when `xcrun -sdk macosx metal` is present (warns and skips if absent or `OMLX_SKIP_KERNELS=true`), and symlinks `~/.local/bin/omlx`.

### 4.3 `bin/run-model medium --omlx` & `lib/run-model-omlx.sh`

1. **Platform & CLI checks:** Rejects `--omlx --vllm`, `--omlx --cli`, non-`medium` profiles, non-numeric `--thinking-budget`, and non-`Darwin`/`arm64` hosts.
2. **Model resolution, validation & shared weight storage:**
   - Default model: `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` under `${MODELS_DIR}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (shared with `medium --vllm`).
   - Local paths (`/*`, `./*`, `../*`, `~*`, or existing directory): rejects `--download-only`; on live run verifies directory exists and canonicalizes `local_model_dir="$(cd "${local_model_dir}" && pwd -P)"` before deriving `omlx_model_id` and creating the staging symlink.
   - Hugging Face repo IDs (`org/repo`): rejects `.` or `..` path segments (e.g., `org/../../etc`) and validates safe repo segments before computing `${MODELS_DIR}/${omlx_model}`.
   - Stages `${omlx_model_dir}/${omlx_model_id} -> ${local_model_dir}` inside `${OMLX_HOME}/run-model-dir` (overridable via `OMLX_MODEL_DIR`), cleaning stale symlinks in that staging dir only.
3. **Per-model settings (`${OMLX_HOME}/model_settings.json`):**
   - Atomically updates `model_alias: "jzaleski/medium"`, `max_context_window`, Qwen4 sampling, `mtp_enabled`, `trust_remote_code`, `thinking_budget_enabled`/`thinking_budget_tokens`, `enable_thinking`, and `chat_template_kwargs` (`version: 4`, failing fast on invalid JSON, creating timestamped backups only on change).
4. **Keyless loopback & non-loopback handling:**
   - Computes effective bind hosts from `host` and any `--host`/`-H`/`--host=`/`-H=` flag in `extra_args`.
   - If loopback-only (`127.0.0.1`, `localhost`, `::1`, `[::1]`): launches `omlx serve` with **no** `--api-key`, and on live launch (when no `auth.api_key` / `OMLX_API_KEY` / `--api-key` is supplied) atomically ensures `${OMLX_HOME}/settings.json` sets `auth.skip_api_key_verification = true` so `/admin` opens directly without prompting to create an API key.
   - If non-loopback (`0.0.0.0`, `::`, `0.0.0.0,::`, LAN IP, hostname):
     - On live launch, atomically ensures `${OMLX_HOME}/settings.json` has `auth.skip_api_key_verification = false` and `auth.allow_unauthenticated_inference = true` (preserving all other keys and any existing `auth.api_key`, failing fast on invalid JSON, backing up only on change) so `/v1/*` inference requires **no API key** from clients.
     - If `settings.json` has no `auth.api_key` and neither `OMLX_API_KEY` nor `--api-key` in `extra_args` is set, passes an ephemeral 64-char hex `--api-key` on `exec omlx serve` (never persisted to `settings.json`, printed as `[EPHEMERAL]` on `--dry-run`) so `omlx`'s `network_auth_error` startup check succeeds without requiring user-managed secrets.

---

## 5. Decisions & Author's Calls

| Item | Decision | Owner |
|---|---|---|
| No API-key layer across stack | Do not add API-key auth to `llama-server`, `vllm`, `whisper`, `test-model`, or `opencode.json` | User |
| Keyless `--omlx` (loopback & non-loopback) | Run keyless on loopback; on non-loopback enable `auth.allow_unauthenticated_inference: true` in `settings.json` with an ephemeral server key when needed so inference remains keyless for clients | User / Author's Call |
| `omlx` installation & `install-dependencies` cleanup | Build `jundot/omlx` from source behind `EXTENDED_BOOTSTRAP=true`; remove redundant Homebrew `llama.cpp` from `bin/install-dependencies`; show exact remediation errors across all `lib/run-model-*.sh` backends | User |
| Drop-in target & port | `bin/run-model medium --omlx` on `HOST:8080` under `jzaleski/medium` alias, coexisting with `medium` (`8080`) and `medium --vllm` (`8081`); `--headless` by default (`--admin` / `OMLX_ADMIN=true` enables `/admin` & `/admin/chat`) | User |
| Security & code-quality hardening | Canonicalize relative local `-m` paths before `ln -s`; reject `..` segments in HF repo IDs; inspect `extra_args` `--host`/`-H` for non-loopback detection | Author's Call |
