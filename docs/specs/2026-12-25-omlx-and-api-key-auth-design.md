# Design: Apple Silicon oMLX Backend (`--omlx`) & Unified API-Key Authentication (`JZALESKI_AI_TOOLS_API_KEY`)

- **Date:** 2026-12-25
- **Branch:** `feat/omlx-and-api-keys`
- **Status:** Approved

---

## 1. Intent & Why

[`rmurdough/agentic-tooling`](https://github.com/rmurdough/agentic-tooling) demonstrated two compelling improvements for running Qwen4-35B-A3B locally on Apple Silicon:

1. **oMLX inference backend (`jundot/omlx`):** Serves `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` natively on Apple Silicon with Lightning MTP speculative decoding, tiered RAM + paged SSD KV caching, vision support, and a configurable thinking-budget loop guard (`thinking_budget_tokens`) — capabilities that `vllm-metal` currently lacks for Qwen4 on macOS (pending upstream `vllm-metal#1485`).
2. **First-class API-key authentication:** Protects local inference servers with a shared secret and wires OpenCode's OpenAI-compatible providers to authenticate cleanly without committing credentials into version control.

The goal of this design is to fold both capabilities natively into `ai-tools` as a true drop-in for the existing `llama.cpp` and `vllm` workflows:

- Add `bin/configure-omlx` behind `EXTENDED_BOOTSTRAP=true` to build `jundot/omlx` from source (symlinked to `~/.local/bin/omlx`) on Apple Silicon macOS while cleanly no-oping on Linux, and remove redundant `llama.cpp` from `bin/install-dependencies` so all three inference engines (`llama.cpp`, `vllm`, `omlx`) are uniformly gated behind `EXTENDED_BOOTSTRAP=true`.
- Add `--omlx` to `bin/run-model medium --omlx` as a drop-in replacement on port `8080` serving under the `jzaleski/medium` alias, sharing the existing `${MODELS_DIR}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp` download directory with `medium --vllm`, and exposing applicable customization flags.
- Standardize API-key authentication across all inference servers (`llama-server`, `vllm serve`, `omlx serve`, and `lib/whisper_server.py`), OpenCode (`home/.config/opencode/opencode.json`), and `bin/test-model` via a single environment variable: `JZALESKI_AI_TOOLS_API_KEY`.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- **Source-built `omlx` bootstrap (`bin/configure-omlx`) & consistent `EXTENDED_BOOTSTRAP` gating:** Guarded by `EXTENDED_BOOTSTRAP=true`, `Darwin` + `arm64` only (clean zero-side-effect no-op on Linux and Intel macOS). Clones/updates `https://github.com/jundot/omlx.git` to `~/src/jundot/omlx`, builds an isolated Python venv at `~/.local/share/omlx/venv`, compiles native custom Metal kernels when Xcode's Metal toolchain is present, and symlinks `~/.local/bin/omlx`. Also remove `llama.cpp` from `bin/install-dependencies` so Homebrew base dependencies stay lightweight and all three inference backends (`llama.cpp`, `vllm`, `omlx`) are consistently opted into via `EXTENDED_BOOTSTRAP=true`.
- **Actionable missing-binary remediation across all backends:** Every `lib/run-model-*.sh` backend verifies its required runtime/binary (`llama-server`/`llama-cli`, `vllm`, `omlx`, `python`/Whisper) and emits a clear error with the exact setup command to fix it (`EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp`, `EXTENDED_BOOTSTRAP=true bin/configure-vllm`, `EXTENDED_BOOTSTRAP=true bin/configure-omlx`, `bin/configure-python`).
- **Drop-in `bin/run-model medium --omlx`:** Uses `lib/run-model-omlx.sh` and `lib/models/medium.sh` to serve `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` in the foreground (`exec omlx serve`) on `HOST:8080` under model alias `jzaleski/medium`, with paged SSD KV cache, `25%` hot cache, Qwen4 sampling defaults, Lightning MTP speculative decoding, and a `12288`-token thinking-budget loop guard, all customizable via CLI flags and env vars.
- **Shared model storage with `medium --vllm`:** Reuses `${MODELS_DIR}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (and `.download-complete` sentinel) so switching between `--vllm` and `--omlx` does not re-download ~35.2 GB of weights.
- **Unified `JZALESKI_AI_TOOLS_API_KEY` authentication:** Uses the user's `JZALESKI_AI_TOOLS_API_KEY` environment variable (e.g., 32–64 chars set in `~/.jzaleskirc-overrides`) across:
  - `lib/run-model-llama-dot-cpp.sh` (`--api-key`, server mode only)
  - `lib/run-model-vllm.sh` (`--api-key`)
  - `lib/run-model-omlx.sh` (`--api-key`)
  - `lib/run-model-whisper.sh` / `lib/whisper_server.py` (`--api-key`, Bearer check on `/v1/*`)
  - `home/.config/opencode/opencode.json` (`"apiKey": "{env:JZALESKI_AI_TOOLS_API_KEY}"` on `local-high`, `local-medium`, `local-low`, `local-text`)
  - `bin/test-model` (`JZALESKI_AI_TOOLS_API_KEY` env var + `--api-key` flag)
- **Comprehensive offline tests & docs:** Update `tests/test_run_model.sh`, `tests/test_opencode_agents_skills.py`, `tests/test_model_smoke.py`, `tests/test_whisper_server.py`, add `tests/test_omlx.sh`, and update `README.md` and `AGENTS.md`.

### Non-Goals
- Adding `--omlx` support for `high`, `low`, `text`, or `transcription` in this iteration (though `PROFILE_BACKENDS` in `lib/models/*.sh` keeps the extension point clean).
- Managing oMLX as a Homebrew formula (`jundot/omlx/omlx`) or background daemon/pidfile lifecycle (`omlx start`, `--daemon`, `--stop`); `bin/run-model` always `exec`s a foreground server process.
- Creating or managing secret key files on disk (`~/.omlx/api-key`, `~/.config/ai-tools/api-key`, etc.) during bootstrap or runtime.
- Modifying `home/.config/opencode/opencode.json` context limits (`65536`) or model IDs (`jzaleski/*`).

### Anti-Goals
- Mutating `~/.config/opencode/opencode.json` dynamically with `jq` at model launch time (breaks `ai-tools`'s static tracked dotfile template).
- Letting `omlx` scan `${MODELS_DIR}` directly (would expose unrelated `unsloth/*` GGUF directories as models).
- Silently allowing unauthenticated non-loopback (`0.0.0.0`, `::`) binds without an explicit `--no-auth` override.
- Breaking existing loopback unit tests when `JZALESKI_AI_TOOLS_API_KEY` is unset in CI/test shells.
- Printing raw `JZALESKI_AI_TOOLS_API_KEY` values in `--dry-run` stdout.

---

## 3. Constraints

- **Platform & Hardware (oMLX):** macOS 15.0+ (Sequoia) on Apple Silicon (`arm64`) only. `bin/configure-omlx` must no-op cleanly (`exit 0`) on Linux and non-`arm64` macOS without modifying shell init scripts or `~/.local`.
- **Python compatibility (oMLX):** `jundot/omlx` `pyproject.toml` specifies `requires-python = ">=3.11,<3.14"`. The repo's `.default-python-version` is `3.12.16`, which satisfies this without any Python version change.
- **Native Metal kernels (`omlx`):** Fast Qwen4/GLM inference requires Xcode with the Metal toolchain (`xcrun -sdk macosx metal`). If only Command Line Tools are installed, `configure-omlx` warns clearly and installs `omlx` without custom kernels rather than failing bootstrap.
- **oMLX CLI & `model_settings.json` schema:**
  - `omlx serve` supports `--base-path`, `--model-dir`, `--host` (comma-separated hosts including `0.0.0.0,::`), `--port`, `--paged-ssd-cache-dir`, `--hot-cache-max-size`, `--no-cache`, and `--api-key`. It does **not** have a `--ctx-size` or `--served-model-name` flag.
  - Per-model aliases (`"model_alias": "jzaleski/medium"`), context limits (`"max_context_window"`), sampling parameters, `"mtp_enabled"`, `"thinking_budget_enabled"`, `"thinking_budget_tokens"`, `"enable_thinking"`, `"chat_template_kwargs"`, and `"trust_remote_code"` live in `<base-path>/model_settings.json` (`version: 4`).
  - `omlx` refuses non-loopback binds (`0.0.0.0`, `::`) without an API key.
- **OpenCode V2 `{env:...}` behavior:** Confirmed in OpenCode V2 docs (`opencode.ai/docs/config`): `{env:JZALESKI_AI_TOOLS_API_KEY}` substitutes the environment variable at load time and resolves to `""` if unset. Because `home/.jzaleskirc` sources `~/.jzaleskirc-overrides` and the `opencode` wrapper uses `--standalone`, OpenCode servers inherit `JZALESKI_AI_TOOLS_API_KEY`.
- **Repo conventions:** Bash scripts use `#!/usr/bin/env bash`, `set -e;`, quoted expansions `"${VAR:-default}"`, and repo-root-relative paths. Zero external OpenCode plugin dependencies.

---

## 4. Approaches Considered

| Approach | Summary | Tradeoffs | Verdict |
|---|---|---|---|
| **1. `JZALESKI_AI_TOOLS_API_KEY` env var + Drop-in `--omlx` backend (`medium`) + source build (`configure-omlx`)** | Read `JZALESKI_AI_TOOLS_API_KEY` across all server launchers, `opencode.json` (`{env:...}`), and `bin/test-model`; build `omlx` from source into `~/.local/share/omlx/venv` under `EXTENDED_BOOTSTRAP=true`; add `lib/run-model-omlx.sh` for `medium --omlx` serving `jzaleski/medium` on port `8080`. | **Pros:** Zero random secret files on disk; trivially rotates/changes keys per host via `.jzaleskirc-overrides`; true drop-in parity across `llama-server`, `vllm`, and `omlx`; tracks upstream `jundot/omlx` commits cleanly. **Cons:** Assumes OpenCode / `bin/run-model` are invoked from a shell where `.jzaleskirc-overrides` is sourced (or the env var is exported). | **Selected** |
| **2. Bootstrap-generated `{file:...}` secret** | Generate a `0600` key file at `~/.config/ai-tools/api-key` during `bin/bootstrap` and reference `"{file:~/.config/ai-tools/api-key}"` in `opencode.json`. | **Pros:** Works even from GUI launches without shell init. **Cons:** Leaves key files on disk and is less ergonomic to manage across multiple hosts than `.jzaleskirc-overrides`. | Rejected (user preference) |
| **3. Daemon-style `omlx start` / separate `omlx` OpenCode provider** | Port `run-qwen4.sh` daemon/pidfile management on port `8000` and register a separate `omlx` provider in `opencode.json`. | **Pros:** Exposes background `omlx start/stop`. **Cons:** Breaks `ai-tools` `bin/run-model` `exec` foreground convention, duplicates lifecycle state, and diverges from `local-medium` / `jzaleski/medium` drop-in parity. | Rejected |

---

## 5. Architecture, Components & Data Flow

### 5.1 Repository Layout Changes

```
.
├── bin/
│   ├── bootstrap                     # Updated: adds configure-omlx after configure-vllm
│   ├── configure-omlx                # New: Darwin arm64 source build of jundot/omlx (EXTENDED_BOOTSTRAP=true)
│   ├── install-dependencies          # Updated: removes redundant Homebrew llama.cpp formula
│   ├── run-model                     # Updated: --omlx, --api-key, --no-auth, --thinking-budget, --hot-cache-max-size, --paged-ssd-cache-dir, --no-cache
│   └── test-model                    # Updated: --api-key / JZALESKI_AI_TOOLS_API_KEY Bearer auth
├── lib/
│   ├── models/
│   │   └── medium.sh                 # Updated: adds omlx to PROFILE_BACKENDS + profile_resolve_omlx / profile_apply_omlx_defaults
│   ├── auth.sh                       # New (sourced helper): shared API-key resolution, loopback vs non-loopback enforcement, redaction helper
│   ├── run-model-llama-dot-cpp.sh    # Updated: passes --api-key when auth key is active (server mode only) + actionable configure-llama-dot-cpp remediation
│   ├── run-model-omlx.sh             # New: model symlink staging, model_settings.json merge, actionable configure-omlx remediation, exec omlx serve
│   ├── run-model-vllm.sh             # Updated: passes --api-key when auth key is active
│   ├── run-model-whisper.sh          # Updated: passes --api-key when auth key is active
│   └── whisper_server.py             # Updated: optional --api-key / JZALESKI_AI_TOOLS_API_KEY Bearer auth on /v1/*
├── home/.config/opencode/
│   └── opencode.json                 # Updated: adds "apiKey": "{env:JZALESKI_AI_TOOLS_API_KEY}" to local-* providers
├── tests/
│   ├── test_model_smoke.py           # Updated: tests Bearer auth header from --api-key and JZALESKI_AI_TOOLS_API_KEY
│   ├── test_omlx.sh                  # New: offline stub tests for bin/configure-omlx and bin/run-model medium --omlx
│   ├── test_opencode_agents_skills.py# Updated: asserts local-* providers wire {env:JZALESKI_AI_TOOLS_API_KEY}
│   ├── test_run_model.sh             # Updated: tests API-key propagation, loopback vs non-loopback enforcement, redaction
│   └── test_whisper_server.py        # Updated: tests Whisper Bearer auth enforcement (401 vs 200)
├── AGENTS.md                         # Updated: documents configure-omlx, --omlx, JZALESKI_AI_TOOLS_API_KEY
└── README.md                         # Updated: documents configure-omlx, --omlx, JZALESKI_AI_TOOLS_API_KEY
```

### 5.2 Shared API-Key Resolution & Security Contract (`lib/auth.sh`)

All server backends (`llama.cpp`, `vllm`, `omlx`, `whisper`) resolve authentication through one shared helper sourced by `bin/run-model`:

1. **Precedence:** `--api-key <key>` CLI flag > `JZALESKI_AI_TOOLS_API_KEY` environment variable.
2. **Conflict check:** Combining `--api-key` and `--no-auth` exits `1`. Passing `--no-auth` clears the active key.
3. **Host classification:** Split `host` on `,` and trim whitespace/`[]`. A host list is **loopback-only** iff every entry is in `{127.0.0.1, localhost, ::1}`. Any other entry (`0.0.0.0`, `::`, LAN IP, hostname) is **non-loopback**.
4. **Enforcement:**
   - **Key active (`--no-auth` not set and key non-empty):**
     - If `${#api_key} < 32`, print a non-fatal warning to stderr recommending 32–64 characters.
     - Pass `--api-key "${api_key}"` to `llama-server` (when `cli_mode != "true"`), `vllm serve`, `omlx serve`, and `whisper_server.py`.
     - **Dry-run redaction:** In `--dry-run` output, replace the literal secret value following `--api-key` with `[REDACTED]` so secrets are never echoed to stdout or captured logs.
   - **Key unset/empty and `--no-auth` not set:**
     - **Non-loopback host:** Exit `1` immediately with an actionable message (`Error: JZALESKI_AI_TOOLS_API_KEY (or --api-key) is required when binding to non-loopback host '${host}'. Set a 32-64 character secret in JZALESKI_AI_TOOLS_API_KEY or pass --no-auth to override.`).
     - **Loopback-only host:** Warn to stderr on live launch (`Notice: JZALESKI_AI_TOOLS_API_KEY is not set; starting without API-key authentication.`) and omit `--api-key`. (Suppress notice on `--dry-run`.)
   - **Explicit `--no-auth` on `--omlx` with non-loopback host:** Fail fast with exit `1` (`Error: oMLX does not permit unauthenticated non-loopback binds; set JZALESKI_AI_TOOLS_API_KEY or bind to loopback.`) since `omlx serve` rejects unauthenticated non-loopback binds.

### 5.3 `bin/configure-omlx` Control Flow

Mirrors `bin/configure-vllm` and `bin/configure-llama-dot-cpp`:

```
bin/configure-omlx [--help | --dry-run]
  │
  ├── Gate 1: OS check (OMLX_UNAME_S / uname -s)
  │     └── != Darwin ──▶ print skip notice ("oMLX setup is only supported on macOS (Apple Silicon), skipping."), exit 0 (zero side effects)
  │
  ├── Gate 2: EXTENDED_BOOTSTRAP check
  │     └── empty/unset ──▶ print skip notice ("EXTENDED_BOOTSTRAP is not set, skipping oMLX setup."), exit 0 (zero side effects)
  │
  ├── Gate 3: Arch check (OMLX_UNAME_M / uname -m)
  │     └── != arm64 ──▶ print skip notice ("oMLX setup requires Apple Silicon (arm64), skipping."), exit 0 (zero side effects)
  │
  ├── Source pyenv (PATH-only on --dry-run) → validate Python (>=3.11, <3.14, arm64)
  ├── Normalize OMLX_VENV_DIR (~/.local/share/omlx/venv) & OMLX_DIR (~/src/jundot/omlx)
  ├── If --dry-run ──▶ print planned actions & exit 0 (zero disk/network mutations)
  │
  ├── Verify git present; configure .jzaleskirc in ~/.bashrc & ~/.zshrc
  ├── Clone or fast-forward pull OMLX_REPO_URL (branch OMLX_BRANCH, default main) at OMLX_DIR
  ├── Ensure venv (recreate if Python major.minor mismatches target Python) → upgrade pip
  ├── Editable install: ${OMLX_VENV_DIR}/bin/pip install --upgrade -e "${OMLX_DIR}"
  ├── Native custom Metal kernels (unless OMLX_SKIP_KERNELS=true):
  │     ├── Probe Metal compiler: xcrun -sdk macosx metal
  │     ├── If missing → warn clearly (Command Line Tools only / no Metal toolchain) and skip custom kernels (non-fatal)
  │     └── If present → install build-system kernel deps (setuptools, cmake, nanobind, mlx from pyproject.toml),
  │         run OMLX_WITH_CUSTOM_KERNEL=1 python setup.py build_ext --inplace --force,
  │         and verify `from omlx.custom_kernels import native_kernel_status`
  └── Symlink ~/.local/bin/omlx -> ${OMLX_VENV_DIR}/bin/omlx & print `omlx --version`
```

### 5.4 `bin/run-model medium --omlx` & `lib/run-model-omlx.sh`

1. **CLI & validation in `bin/run-model`:**
   - `--omlx` cannot be combined with `--vllm` or `--cli`.
   - Requires `omlx` in `PROFILE_BACKENDS` (currently `medium`; other purposes exit `1` with a clear error).
   - `lib/run-model-omlx.sh` checks `Darwin` + `arm64` (respecting `OMLX_UNAME_S` / `OMLX_UNAME_M` overrides for offline tests) and exits `1` on Linux or Intel macOS.
2. **Model resolution & shared weight storage:**
   - `profile_resolve_omlx` in `lib/models/medium.sh` sets `default_omlx_model="mlx-community/Qwen4-35B-A3B-oQ4e-mtp"`, `default_thinking_budget="12288"`, `default_hot_cache_max_size="25%"`, and Qwen4 sampling defaults (`temp=1.0`, `top_p=0.95`, `top_k=20`, `min_p=0.0`, `presence_penalty=0.0`, `repeat_penalty=1.0`).
   - If `-m` is unset or a Hugging Face repo ID (`org/repo`), weights resolve to `${MODELS_DIR}/<repo>` (identical to `--vllm`), downloaded via `${HF_BIN} download` and tracked with `.download-complete`. If `-m` is a local path, that directory is used directly (and `--download-only` is rejected, matching `--vllm`).
   - To avoid `omlx` scanning unrelated GGUFs in `${MODELS_DIR}` (and without touching user-managed directories in `~/.omlx/models`), `run-model-omlx.sh` stages a symlink `${omlx_model_dir}/${omlx_model_id} -> ${local_model_dir}` inside a dedicated staging dir (default `${OMLX_HOME}/run-model-dir`, cleaning stale symlinks in that staging dir only; overridable via `OMLX_MODEL_DIR`). `omlx_model_id` is the basename of the repo/dir (e.g., `Qwen4-35B-A3B-oQ4e-mtp`).
3. **Per-model settings (`${OMLX_HOME}/model_settings.json`):**
   - Before launching `omlx serve` (skipped on `--dry-run`), `lib/run-model-omlx.sh` runs a small Python stdlib `json` updater (using the resolved Python binary) that atomically updates `${OMLX_HOME}/model_settings.json` (`version: 4`, preserving all other models, backing up only when content changes):
     - `model_alias`: `"${PROFILE_ALIAS}"` (`"jzaleski/medium"`)
     - `max_context_window`: `${ctx_size}` (default `65536`)
     - `temperature`, `top_p`, `top_k`, `min_p`, `presence_penalty`, `repetition_penalty`: resolved profile/CLI values
     - `mtp_enabled`: `true` if `speculative != "false"` and `model.safetensors.index.json` contains `mtp.*` / `*.mtp.*` weights; else `false`
     - `trust_remote_code`: `true` if `tokenizer_config.json` contains a non-null `auto_map`; else omitted
     - `thinking_budget_enabled` / `thinking_budget_tokens`: `true` / `${thinking_budget}` when `thinking_budget > 0` and `reasoning != "off"`; else `false` / `null`
     - `enable_thinking`: `false` when `reasoning == "off"`; else `null`
     - `chat_template_kwargs`: parsed JSON when set (e.g., `{"reasoning_effort":"high"}` when `reasoning != "off"` unless overridden via `--chat-template-kwargs`)
4. **Foreground execution (`exec omlx serve`):**
   - Invokes `omlx serve` with:
     - `--base-path "${omlx_home}"`
     - `--model-dir "${omlx_model_dir}"`
     - `--host "${host}"`
     - `--port "${port}"` (default `8080`)
     - `--paged-ssd-cache-dir "${omlx_cache_dir}"` and `--hot-cache-max-size "${hot_cache_max_size}"` (default `${OMLX_HOME}/cache` and `25%`), or `--no-cache` when `--no-cache` / `OMLX_NO_CACHE=true` is set
     - `--headless`? *(Author's Call — keep web UI enabled by default so `/admin` remains accessible, while users can pass `-- --headless` if desired)*
     - `--api-key "${api_key}"` when active
     - `"${extra_args[@]}"`

### 5.5 OpenCode, Whisper & `bin/test-model` Integration

- **`home/.config/opencode/opencode.json`:** Add `"apiKey": "{env:JZALESKI_AI_TOOLS_API_KEY}"` inside `providers.<id>.settings` for `local-high`, `local-medium`, `local-low`, and `local-text`.
- **`lib/whisper_server.py` & `lib/run-model-whisper.sh`:**
  - `whisper_server.py` accepts `--api-key` (default `os.getenv("JZALESKI_AI_TOOLS_API_KEY") or ""`).
  - When `api_key` is non-empty, `GET /v1/models` and `POST /v1/audio/transcriptions` require `Authorization: Bearer <key>` verified via `hmac.compare_digest` (returning HTTP `401` JSON `{"error": "Unauthorized"}` on missing/invalid header). `GET /health` remains accessible for liveness checks.
  - `lib/run-model-whisper.sh` forwards `--api-key` through the shared `lib/auth.sh` helper (with `--dry-run` redaction).
- **`bin/test-model`:**
  - Accepts `--api-key` (default `os.getenv("JZALESKI_AI_TOOLS_API_KEY", "")`).
  - When non-empty, attaches `Authorization: Bearer <key>` to all HTTP requests (`http_json` and `check_streaming`).

---

## 6. Error Handling & Edge Cases

- **Conflicting flags:** `--omlx --vllm`, `--omlx --cli`, `--api-key ... --no-auth`, invalid `--thinking-budget` (must be non-negative integer), or `--omlx` on non-`medium` profiles fail immediately with exit `1` and clear stderr diagnostics.
- **Unset `JZALESKI_AI_TOOLS_API_KEY` on non-loopback bind:** Fails fast with exit `1` before starting any server.
- **Missing backend binaries on live launch:** Each backend fails with exit `1` and exact remediation steps:
  - `llama-server` / `llama-cli`: `Error: <bin> not found. Please run: EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp (or EXTENDED_BOOTSTRAP=true bin/bootstrap)`
  - `vllm`: `Error: vllm not found. Please run: EXTENDED_BOOTSTRAP=true bin/configure-vllm`
  - `omlx`: `Error: omlx not found. Please run: EXTENDED_BOOTSTRAP=true bin/configure-omlx`
  - `python` / `whisper`: `Error: Python 3 not found. Please run bin/configure-python` / `pip install -r requirements.txt`
- **Missing Xcode Metal toolchain during `configure-omlx`:** Warns clearly about slower generic fallback and continues without custom kernels (`OMLX_SKIP_KERNELS=true` also skips cleanly).
- **Local model directory passed via `-m /path/to/dir` with `--omlx`:** Rejected when combined with `--download-only`, verified to exist on live run, and symlinked into `${omlx_model_dir}` by basename without invoking `hf download`.
- **Corrupt or existing `model_settings.json`:** If existing `model_settings.json` is invalid JSON, fail fast with a clear error rather than overwriting user settings; if valid and changed, write a timestamped backup before atomic `os.replace`.

---

## 7. Testing Approach

All verification uses offline unit and stub-based tests (no multi-GB downloads or live Metal builds required in CI):

1. **`tests/test_omlx.sh` (new):**
   - Mirrors `tests/test_vllm.sh`: tests `bin/bootstrap` ordering (`configure-omlx` after `configure-vllm`), `bin/configure-omlx --help`, unknown-flag rejection, zero-side-effect skips (Linux, Intel macOS, `EXTENDED_BOOTSTRAP` unset), `--dry-run` plan output, stubbed source build + custom kernel build + venv Python-mismatch recreation + `~/.local/bin/omlx` symlink.
   - Tests `bin/run-model medium --omlx` validation (`--vllm` conflict, `--cli` conflict, unsupported tier rejection, non-Darwin rejection), `--dry-run` output (host, port `8080`, `--base-path`, `--model-dir`, `--paged-ssd-cache-dir`, `--hot-cache-max-size`, `--no-cache`), `--download-only --dry-run`, custom `-m` handling, and `model_settings.json` generation (mocking `model.safetensors.index.json` and `tokenizer_config.json` to verify `model_alias == "jzaleski/medium"`, `mtp_enabled`, `thinking_budget_tokens`, `trust_remote_code`, and idempotent backup behavior).
2. **`tests/test_run_model.sh` & `tests/test_vllm.sh`:**
   - Extend with `JZALESKI_AI_TOOLS_API_KEY` / `--api-key` / `--no-auth` coverage across `llama-server`, `vllm`, and `whisper`: loopback unset behavior, non-loopback unset rejection, `--dry-run` `[REDACTED]` output, `--cli` mode omitting `--api-key`, and `--api-key` + `--no-auth` conflict.
3. **`tests/test_opencode_agents_skills.py`:**
   - Assert every provider in `REQUIRED_LOCAL_PROVIDERS` defines `settings.apiKey == "{env:JZALESKI_AI_TOOLS_API_KEY}"`.
4. **`tests/test_model_smoke.py` & `tests/test_whisper_server.py`:**
   - Mock servers requiring `Authorization: Bearer <token>`: verify `bin/test-model` succeeds with `JZALESKI_AI_TOOLS_API_KEY` and `--api-key`, and fails cleanly (`401`) when key is missing/wrong.
   - Unit test `WhisperRequestHandler` returning `401` on `/v1/models` and `/v1/audio/transcriptions` when `--api-key` is configured and missing/wrong, `200` when valid, and `200` on `/health`.

---

## 8. Decisions & Author's Calls

| Item | Decision | Owner |
|---|---|---|
| Primary API key mechanism | `JZALESKI_AI_TOOLS_API_KEY` env var (32–64 chars, managed in `~/.jzaleskirc-overrides`) | User |
| `omlx` installation method | Source build (`jundot/omlx`) behind `EXTENDED_BOOTSTRAP=true` symlinked to `~/.local/bin/omlx`; no-op on Linux | User |
| Drop-in target & port | `bin/run-model medium --omlx` on `HOST:8080` under `jzaleski/medium` alias | User |
| `opencode.json` wiring | Static `"{env:JZALESKI_AI_TOOLS_API_KEY}"` across all 4 `local-*` providers | User |
| Unset key policy | Fail fast on non-loopback binds (unless `--no-auth`); warn and run unauthenticated on loopback-only binds | Author's Call |
| `--dry-run` secret handling | Print `--api-key [REDACTED]` in `--dry-run` output while passing raw secret on live `exec` | Author's Call |
| Whisper auth coverage | Include `lib/whisper_server.py` under `JZALESKI_AI_TOOLS_API_KEY` (`/v1/*` protected, `/health` open) | Author's Call |
| `omlx` web UI & cache defaults | Keep `/admin` web UI enabled (no `--headless` by default; pass `-- --headless` if unwanted); default `--paged-ssd-cache-dir ~/.omlx/cache`, `--hot-cache-max-size 25%`, `THINKING_BUDGET=12288` | Author's Call |
| `omlx` context window (`max_context_window`) | Default `65536` matching `ai-tools` tiers (`-c`/`CTX_SIZE` overrides; `opencode.json` stays `65536`) | Author's Call |
| Remove `llama.cpp` from `bin/install-dependencies` | Remove redundant Homebrew `llama.cpp`; all 3 LLM backends build from source under `EXTENDED_BOOTSTRAP=true` with clear missing-binary remediation in `lib/run-model-*.sh` | User |
