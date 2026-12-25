# oMLX Backend & Unified API-Key Auth Implementation Plan

> **For agentic workers:** Use skills/coder to implement each task. Read the full task description — don't summarize or skip steps.

**Goal:** Add source-built Apple Silicon oMLX support (`bin/configure-omlx`, `bin/run-model medium --omlx`), unify API-key authentication via `JZALESKI_AI_TOOLS_API_KEY` across all server backends, OpenCode, and `bin/test-model`, and remove redundant Homebrew `llama.cpp` from `bin/install-dependencies`.

**Architecture:** Extract shared API-key resolution, host loopback classification, and `--dry-run` redaction into `lib/auth.sh` sourced by `bin/run-model`, wiring `--api-key` into `llama-server`, `vllm serve`, `omlx serve`, and `lib/whisper_server.py`. Add `bin/configure-omlx` behind `EXTENDED_BOOTSTRAP=true` (Darwin `arm64` only, no-op on Linux) and `lib/run-model-omlx.sh` + `lib/models/medium.sh` to serve `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` on port `8080` under `jzaleski/medium` while sharing weights with `medium --vllm`.

**Tech Stack:** Bash (`#!/usr/bin/env bash`, `set -e;`), Python 3.12 stdlib (`json`, `hmac`, `urllib`, `http.server`, `unittest`), OpenCode V2 JSON (`{env:...}`), `llama.cpp`, `vllm`, `omlx` (`jundot/omlx`).

**Spec:** `docs/specs/2026-12-25-omlx-and-api-key-auth-design.md`

## Global Constraints

- **Platform scope (oMLX):** `bin/configure-omlx` and `bin/run-model medium --omlx` apply only to macOS (`Darwin`) on Apple Silicon (`arm64`). `bin/configure-omlx` must no-op with exit `0` and zero filesystem/shell-init side effects on Linux and non-`arm64` macOS.
- **Python version:** `.default-python-version` remains `3.12.16` (satisfies `jundot/omlx` `requires-python = ">=3.11,<3.14"`).
- **Bash style:** `#!/usr/bin/env bash`, `set -e;`, quoted variable expansions `"${VAR:-default}"`, `repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"`.
- **No secret files on disk:** Authentication uses `JZALESKI_AI_TOOLS_API_KEY` (overrideable via `--api-key` / `--no-auth`), never generated key files on disk.
- **Zero external OpenCode dependencies:** `home/.config/opencode/opencode.json` uses static `"{env:JZALESKI_AI_TOOLS_API_KEY}"` across all 4 `local-*` providers.
- **No regressions:** All existing tests (`test_run_model.sh`, `test_vllm.sh`, `test_opencode_wrapper.sh`, `python3 -m unittest discover -s tests`) must pass.

## Review Focus

1. **Non-loopback host classification (`0.0.0.0,::`, `[::]`, LAN IP):** `lib/auth.sh` must reject unset `JZALESKI_AI_TOOLS_API_KEY` with exit `1` on any non-loopback host unless `--no-auth` is passed, while allowing loopback (`127.0.0.1`, `localhost`, `::1`, `[::1]`) without error; `--omlx` must reject even `--no-auth` on non-loopback hosts.
2. **Dry-run secret redaction:** When `JZALESKI_AI_TOOLS_API_KEY` or `--api-key` is set, `--dry-run` stdout across all backends (`llama-server`, `vllm`, `omlx`, `whisper`) must print `--api-key [REDACTED]`, never the literal secret.
3. **Invalid `model_settings.json` preservation:** If `${OMLX_HOME}/model_settings.json` contains malformed JSON, `lib/run-model-omlx.sh` must fail fast with exit `1` rather than overwriting it; valid updates preserve other models and create a timestamped backup only on actual change.
4. **Clean `-m` model switching in oMLX:** Stale symlinks in `${OMLX_MODEL_DIR}` (`~/.omlx/run-model-dir`) must be cleared before linking the active model so `omlx serve` serves only the requested model without touching `~/.omlx/models` or `${MODELS_DIR}`.
5. **Streaming SSE auth in `bin/test-model`:** `check_streaming()` builds a raw `urllib.request.Request` outside `http_json()`, so it must explicitly attach `Authorization: Bearer <key>` when an API key is active.

---

### Task 1: Shared Auth Helper (`lib/auth.sh`), `bin/run-model` CLI & Existing Backend Integration

**Files:**
- Create: `lib/auth.sh`
- Modify: `bin/run-model`
- Modify: `lib/run-model-llama-dot-cpp.sh`
- Modify: `lib/run-model-vllm.sh`
- Modify: `lib/run-model-whisper.sh`
- Modify: `tests/test_run_model.sh`
- Modify: `tests/test_vllm.sh`

**Interfaces:**
- Produces (`lib/auth.sh`):
  - `is_loopback_host_list(host_str: str) -> exit code 0|1` — returns `0` iff all comma-separated trimmed/unbracketed entries are in `{127.0.0.1, localhost, ::1}` (non-empty).
  - `resolve_auth_config(host: str, backend: str, dry_run: str)` — resolves `api_key` from `api_key_cli_val` (if `api_key_cli=="true"`) or `JZALESKI_AI_TOOLS_API_KEY`; handles `no_auth`, enforces non-loopback requirement, warns if `${#api_key} < 32`, warns to stderr on live loopback launch if unset.
  - `print_redacted_cmd(args...)` — prints command tokens to stdout, replacing the token immediately after `--api-key` (or `--api-key=...` suffix) with `[REDACTED]`.
- Produces (`bin/run-model`):
  - Parses `--omlx`, `--api-key <key>`, `--no-auth`, `--thinking-budget <n>`, `--hot-cache-max-size <size>`, `--paged-ssd-cache-dir <dir>`, `--no-cache`.
  - Validates `--omlx` cannot combine with `--vllm` or `--cli`, requires `omlx` in `PROFILE_BACKENDS`, validates `--thinking-budget` is a non-negative integer when set, and dispatches `use_omlx == "true"` to `source "${repo_root}/lib/run-model-omlx.sh"; run_omlx_backend;`.

- [ ] **Step 1: Write failing auth and remediation tests in `tests/test_run_model.sh` and `tests/test_vllm.sh`**

Append to `tests/test_run_model.sh`:
- `JZALESKI_AI_TOOLS_API_KEY="0123456789abcdef0123456789abcdef"` with `text --dry-run` emits `--api-key [REDACTED]` and NOT `0123456789abcdef0123456789abcdef`.
- `JZALESKI_AI_TOOLS_API_KEY="0123456789abcdef0123456789abcdef"` with `text --cli --dry-run` omits `--api-key`.
- `JZALESKI_AI_TOOLS_API_KEY="0123456789abcdef0123456789abcdef"` with `transcription --dry-run` emits `--api-key [REDACTED]` and NOT the literal key.
- `HOST=0.0.0.0` (and `HOST="0.0.0.0,::"`) with `JZALESKI_AI_TOOLS_API_KEY=""` on `text --dry-run` exits `1` and mentions `JZALESKI_AI_TOOLS_API_KEY`.
- `HOST=0.0.0.0` with `--no-auth` and `JZALESKI_AI_TOOLS_API_KEY=""` on `text --dry-run` exits `0` and omits `--api-key`.
- `--api-key mysecret --no-auth` exits `1`.
- Missing `llama-server` binary error mentions `EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp`.

Append to `tests/test_vllm.sh`:
- `JZALESKI_AI_TOOLS_API_KEY="0123456789abcdef0123456789abcdef"` with `medium --vllm --dry-run` emits `--api-key [REDACTED]` and NOT the literal secret.
- `HOST=0.0.0.0` with `JZALESKI_AI_TOOLS_API_KEY=""` on `medium --vllm --dry-run` exits `1` and mentions `JZALESKI_AI_TOOLS_API_KEY`.

- [ ] **Step 2: Run tests to verify they fail**

Run: `bash tests/test_run_model.sh` and `bash tests/test_vllm.sh`
Expected: FAIL on the newly added assertions (`--api-key` not recognized / `[REDACTED]` missing / `configure-llama-dot-cpp` not in error).

- [ ] **Step 3: Create `lib/auth.sh`**

Implement `is_loopback_host_list`, `resolve_auth_config`, and `print_redacted_cmd` with `#!/usr/bin/env bash` and `set -e;`:
- `is_loopback_host_list`: splits `host` on `,`, strips whitespace and `[`/`]`, returns `1` if empty or any token is not `127.0.0.1`, `localhost`, or `::1`.
- `resolve_auth_config`: checks conflict (`api_key_cli == "true" && no_auth == "true"` -> exit `1`). If `no_auth == "true"`, clears `api_key=""`; if `backend == "omlx"` and `! is_loopback_host_list "${host}"`, prints error (`oMLX does not permit unauthenticated non-loopback binds`) and exits `1`; returns `0`. Otherwise sets `api_key` from `api_key_val` (`--api-key` or `JZALESKI_AI_TOOLS_API_KEY`). If empty: if `! is_loopback_host_list "${host}"`, prints error citing `JZALESKI_AI_TOOLS_API_KEY`, `--api-key`, `--no-auth` and exits `1`; else if `dry_run != "true"`, prints notice to stderr. If non-empty and `${#api_key} < 32`, warns to stderr recommending 32–64 chars.
- `print_redacted_cmd`: iterates args; when previous arg was `--api-key`, prints `[REDACTED]`; when arg is `--api-key=*`, prints `--api-key=[REDACTED]`; otherwise prints arg unchanged, space-separated.

- [ ] **Step 4: Update `bin/run-model`, `lib/run-model-llama-dot-cpp.sh`, `lib/run-model-vllm.sh`, and `lib/run-model-whisper.sh`**

- In `bin/run-model`:
  - Add help entries and parsing for `--omlx`, `--api-key <key>` (`--api-key=*`), `--no-auth`, `--thinking-budget <n>` (`--thinking-budget=*`), `--hot-cache-max-size <size>` (`--hot-cache-max-size=*`), `--paged-ssd-cache-dir <dir>` (`--paged-ssd-cache-dir=*`), `--no-cache`.
  - Defaults: `use_omlx="false"`, `api_key_val="${JZALESKI_AI_TOOLS_API_KEY:-}"`, `api_key_cli="false"`, `no_auth="false"`, `thinking_budget="${THINKING_BUDGET:-}"`, `hot_cache_max_size="${OMLX_HOT_CACHE_MAX_SIZE:-}"`, `paged_ssd_cache_dir="${OMLX_CACHE_DIR:-}"`, `omlx_no_cache="${OMLX_NO_CACHE:-false}"`.
  - Validate `--omlx` + `--vllm` conflict (`exit 1`), `--omlx` + `--cli` conflict (`exit 1`), `use_omlx == "true"` requires `profile_supports_backend "omlx"` (`exit 1`), and `thinking_budget` matches `^[0-9]+$` when non-empty (`exit 1`).
  - Source `${repo_root}/lib/auth.sh`. Determine `selected_backend`: `"omlx"` if `use_omlx == "true"`, `"vllm"` if `use_vllm == "true"`, `"whisper"` if `profile_supports_backend "whisper"`, else `"llama.cpp"`. Call `resolve_auth_config "${host}" "${selected_backend}" "${dry_run}"` (skipping auth enforcement only when `download_only == "true"` or `cli_mode == "true"`? Note: still check `--api-key`/`--no-auth` conflict, and skip `--api-key` enforcement on `--download-only` and `--cli`).
  - Dispatch `use_omlx == "true"` -> `source "${repo_root}/lib/run-model-omlx.sh"; run_omlx_backend;`.
- In `lib/run-model-llama-dot-cpp.sh`:
  - When `cli_mode != "true"` and `[[ -n "${api_key:-}" ]]`, append `--api-key "${api_key}"` to `cmd_args`.
  - On `dry_run == "true"`, call `print_redacted_cmd "${target_bin}" "${cmd_args[@]}" "${extra_args[@]}"`.
  - Update missing-binary error on line 243 to: `echo "Error: ${target_name} not found. Please run: EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp (or brew install llama.cpp)." >&2;`
- In `lib/run-model-vllm.sh`:
  - When `[[ -n "${api_key:-}" ]]`, append `--api-key "${api_key}"` to `cmd_args`.
  - On `dry_run == "true"`, use `print_redacted_cmd` so `--api-key` is redacted.
- In `lib/run-model-whisper.sh`:
  - When `[[ -n "${api_key:-}" ]]`, append `--api-key "${api_key}"` to `cmd_args`.
  - On `dry_run == "true"`, use `print_redacted_cmd` so `--api-key` is redacted.

- [ ] **Step 5: Run `tests/test_run_model.sh` and `tests/test_vllm.sh` to verify pass**

Run: `bash tests/test_run_model.sh && bash tests/test_vllm.sh`
Expected: All existing and new assertions PASS, exit code 0.

- [ ] **Step 6: Commit Task 1**

```bash
git add lib/auth.sh bin/run-model lib/run-model-llama-dot-cpp.sh lib/run-model-vllm.sh lib/run-model-whisper.sh tests/test_run_model.sh tests/test_vllm.sh
git commit -m "feat: add shared JZALESKI_AI_TOOLS_API_KEY auth and --omlx CLI plumbing"
```

---

### Task 2: `bin/install-dependencies` Cleanup, `bin/configure-omlx`, and `bin/bootstrap` Wiring

**Files:**
- Modify: `bin/install-dependencies:28-45`
- Create: `bin/configure-omlx` (executable `chmod +x`)
- Modify: `bin/bootstrap:67-75`
- Create: `tests/test_omlx.sh`

**Interfaces:**
- Produces (`bin/configure-omlx`):
  - Flags: `-h|--help`, `--dry-run`. Unknown flags exit `1`.
  - Env vars: `EXTENDED_BOOTSTRAP`, `OMLX_VENV_DIR` (`$HOME/.local/share/omlx/venv`), `OMLX_DIR` (`$HOME/src/jundot/omlx`), `OMLX_REPO_URL` (`https://github.com/jundot/omlx.git`), `OMLX_BRANCH` (`main`), `OMLX_PYTHON`, `OMLX_SKIP_KERNELS`, `OMLX_UNAME_S`, `OMLX_UNAME_M`.
  - Installs editable `jundot/omlx` + custom Metal kernels (if Xcode Metal compiler available and `OMLX_SKIP_KERNELS != true`) and symlinks `$HOME/.local/bin/omlx -> ${OMLX_VENV_DIR}/bin/omlx`.

- [ ] **Step 1: Write failing tests in `tests/test_omlx.sh`**

Create `tests/test_omlx.sh` (executable) testing:
- `bin/install-dependencies` does not contain `llama.cpp`.
- `bin/bootstrap` lists `configure-omlx` after `configure-vllm`.
- `bin/configure-omlx --help` exits `0` and mentions `EXTENDED_BOOTSTRAP`, `OMLX_VENV_DIR`, `OMLX_DIR`.
- `bin/configure-omlx --bad-flag` exits `1`.
- Linux (`OMLX_UNAME_S=Linux EXTENDED_BOOTSTRAP=true`), Intel macOS (`OMLX_UNAME_S=Darwin OMLX_UNAME_M=x86_64 EXTENDED_BOOTSTRAP=true`), and unset `EXTENDED_BOOTSTRAP` (`OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64`) all exit `0` with zero side effects (`~/.bashrc`, `~/.zshrc`, `~/.local/share/omlx`, `~/.local/bin`, `~/src/jundot` not created).
- `--dry-run` on `Darwin` `arm64` with `EXTENDED_BOOTSTRAP=true` and stub Python 3.12 prints planned actions and exits `0` with zero side effects.
- Stubbed full `Darwin` `arm64` build: fake `git` repo (`OMLX_REPO_URL=file://...`) with `pyproject.toml`, fake `python3.12` + `pip` + `xcrun` (with Metal present and missing Metal fallback), verifies venv creation, `pip install -e`, `OMLX_WITH_CUSTOM_KERNEL=1 setup.py build_ext --inplace --force` + `native_kernel_status()` check, venv recreation on Python `major.minor` mismatch, and `~/.local/bin/omlx` symlink.

- [ ] **Step 2: Run `bash tests/test_omlx.sh` to verify it fails**

Run: `bash tests/test_omlx.sh`
Expected: FAIL (`bin/configure-omlx` does not exist yet).

- [ ] **Step 3: Remove `llama.cpp` from `bin/install-dependencies`, add `configure-omlx` to `bin/bootstrap`, and create `bin/configure-omlx`**

- Edit `bin/install-dependencies` to remove the `llama.cpp \` line.
- Edit `bin/bootstrap` to append `configure-omlx \` after `configure-vllm \` in `bin_scripts=(...)`.
- Create `bin/configure-omlx` (`chmod +x`) following `bin/configure-vllm`'s exact gate ordering:
  1. Parse `-h|--help`, `--dry-run`, unknown option -> `exit 1`.
  2. Gate 1: `os_type="${OMLX_UNAME_S:-"$(uname -s 2>/dev/null || echo "unknown")"}"` -> if `!= "Darwin"`, print skip message and `exit 0`.
  3. Gate 2: `if [ -z "${EXTENDED_BOOTSTRAP:-}" ]; then` -> print skip message and `exit 0`.
  4. Gate 3: `arch_type="${OMLX_UNAME_M:-"$(uname -m 2>/dev/null || echo "unknown")"}"` -> if `!= "arm64"`, print skip message and `exit 0`.
  5. `source_pyenv "${dry_run}"` (PATH-only on `--dry-run`), `find_python` (`OMLX_PYTHON` -> `pyenv which python3` -> `python3`), `validate_python_version` (`>= 3.11, < 3.14`, native `arm64`).
  6. Normalize `OMLX_VENV_DIR` and `OMLX_DIR`. If `--dry-run`, print plan and `exit 0`.
  7. Verify `git` present, `configure_shell_init`, clone/fast-forward-pull `OMLX_REPO_URL` (`OMLX_BRANCH`), `ensure_venv` (recreate on Python `major.minor` mismatch), upgrade `pip`, `pip install --upgrade -e "${OMLX_DIR}"`.
  8. Custom Metal kernels (unless `OMLX_SKIP_KERNELS=true`): probe `xcrun -sdk macosx metal -o ...` (or `xcodebuild -downloadComponent MetalToolchain` if missing? Only probe non-interactively; if Metal compiler unavailable, print clear warning and skip custom kernels without failing). When Metal compiler is available: read `setuptools`/`cmake`/`nanobind`/`mlx` build-system requirements from `${OMLX_DIR}/pyproject.toml` via Python `tomllib`, `pip install --quiet ...`, run `(cd "${OMLX_DIR}" && OMLX_WITH_CUSTOM_KERNEL=1 "${OMLX_VENV_DIR}/bin/python" setup.py build_ext --inplace --force)`, and verify `from omlx.custom_kernels import native_kernel_status`.
  9. Symlink `~/.local/bin/omlx -> ${OMLX_VENV_DIR}/bin/omlx` and print `omlx --version || true`.

- [ ] **Step 4: Run `bash tests/test_omlx.sh` to verify pass**

Run: `bash tests/test_omlx.sh`
Expected: All assertions PASS, exit code 0.

- [ ] **Step 5: Commit Task 2**

```bash
git add bin/install-dependencies bin/bootstrap bin/configure-omlx tests/test_omlx.sh
git commit -m "feat: add source-built bin/configure-omlx and remove brew llama.cpp"
```

---

### Task 3: `lib/models/medium.sh`, `lib/run-model-omlx.sh`, and `run-model medium --omlx` Tests

**Files:**
- Modify: `lib/models/medium.sh`
- Create: `lib/run-model-omlx.sh`
- Modify: `tests/test_omlx.sh`

**Interfaces:**
- Consumes:
  - `bin/run-model` parsed variables (`purpose`, `host`, `port`, `model`, `ctx_size`, `temp`, `top_k`, `top_p`, `min_p`, `presence_penalty`, `repeat_penalty`, `reasoning`, `reasoning_effort`, `speculative`, `chat_template_kwargs`, `chat_template_kwargs_cli`, `thinking_budget`, `hot_cache_max_size`, `paged_ssd_cache_dir`, `omlx_no_cache`, `download_only`, `dry_run`, `extra_args`, `MODELS_DIR`, `repo_root`).
  - `lib/auth.sh` (`api_key`, `print_redacted_cmd`).
- Produces (`lib/models/medium.sh`):
  - `PROFILE_BACKENDS="llama.cpp vllm omlx"`
  - `profile_resolve_omlx()` — sets `default_omlx_model="mlx-community/Qwen4-35B-A3B-oQ4e-mtp"`, `default_thinking_budget="12288"`, `default_hot_cache_max_size="25%"`.
  - `profile_apply_omlx_defaults()` — sets default `port`, `temp=1.0`, `top_k=20`, `top_p=0.95`, `min_p=0.0`, `presence_penalty=0.0`, `repeat_penalty=1.0`, `reasoning=on`, `reasoning_effort=high`, `thinking_budget=12288`, `hot_cache_max_size=25%`, and `chat_template_kwargs` (`{"reasoning_effort":"high"}` unless `reasoning == "off"` or CLI override).
- Produces (`lib/run-model-omlx.sh`):
  - `run_omlx_backend()`

- [ ] **Step 1: Add failing `bin/run-model medium --omlx` tests to `tests/test_omlx.sh`**

Append tests to `tests/test_omlx.sh`:
- `bin/run-model medium --omlx --vllm --dry-run` exits `1`.
- `bin/run-model medium --omlx --cli --dry-run` exits `1`.
- `bin/run-model text --omlx --dry-run` exits `1`.
- `OMLX_UNAME_S=Linux bin/run-model medium --omlx --dry-run` exits `1`.
- `OMLX_UNAME_S=Darwin OMLX_UNAME_M=x86_64 bin/run-model medium --omlx --dry-run` exits `1`.
- `OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 bin/run-model medium --omlx --dry-run` (with `JZALESKI_AI_TOOLS_API_KEY="0123456789abcdef0123456789abcdef"`) exits `0` and emits `omlx serve`, `--base-path`, `--model-dir`, `--host 127.0.0.1`, `--port 8080`, `--paged-ssd-cache-dir`, `--hot-cache-max-size 25%`, `--api-key [REDACTED]`, and NOT the literal key.
- `--no-cache` omits `--paged-ssd-cache-dir` and `--hot-cache-max-size` and emits `--no-cache`.
- `HOST="0.0.0.0,::"` with `JZALESKI_AI_TOOLS_API_KEY` passes `--host 0.0.0.0,::` cleanly; without `JZALESKI_AI_TOOLS_API_KEY` exits `1` (even with `--no-auth`).
- Missing `omlx` binary on live run exits `1` and stderr prints `EXTENDED_BOOTSTRAP=true bin/configure-omlx`.
- `--download-only --dry-run` prints `hf download mlx-community/Qwen4-35B-A3B-oQ4e-mtp --local-dir .../mlx-community/Qwen4-35B-A3B-oQ4e-mtp`.
- Local `-m /path/to/dir --download-only` exits `1`.
- Live stubbed `omlx` run with pre-seeded model dir (`model.safetensors.index.json` containing `"mtp.layers.0.weight"`, `tokenizer_config.json` containing `"auto_map": {}`):
  - Verifies staging symlink `${OMLX_HOME}/run-model-dir/Qwen4-35B-A3B-oQ4e-mtp` points to `${MODELS_DIR}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp` and stale symlinks in `run-model-dir` are removed.
  - Verifies `${OMLX_HOME}/model_settings.json` has `version == 4`, `models["Qwen4-35B-A3B-oQ4e-mtp"].model_alias == "jzaleski/medium"`, `max_context_window == 65536`, `mtp_enabled == true`, `trust_remote_code == true`, `thinking_budget_enabled == true`, `thinking_budget_tokens == 12288`, `temperature == 1.0`, `top_p == 0.95`, `top_k == 20`, `min_p == 0.0`, `presence_penalty == 0.0`, `repetition_penalty == 1.0`, `chat_template_kwargs == {"reasoning_effort": "high"}`.
  - Verifies idempotency (second run with same settings creates no `.bak.*`), backup creation when settings change (e.g. `--thinking-budget 8192 --no-speculative`), and fail-fast on invalid JSON `model_settings.json`.

- [ ] **Step 2: Run `bash tests/test_omlx.sh` to verify the new tests fail**

Run: `bash tests/test_omlx.sh`
Expected: FAIL (`lib/run-model-omlx.sh` not found / `omlx` unsupported for `medium`).

- [ ] **Step 3: Update `lib/models/medium.sh` and create `lib/run-model-omlx.sh`**

- In `lib/models/medium.sh`:
  - Update `PROFILE_BACKENDS="llama.cpp vllm omlx"`.
  - Add `profile_resolve_omlx()` and `profile_apply_omlx_defaults()`.
- Create `lib/run-model-omlx.sh`:
  - `find_omlx()` (checks `~/.local/bin/omlx`, `${OMLX_VENV_DIR}/bin/omlx`, `/usr/local/bin/omlx`, `/opt/homebrew/bin/omlx`, `PATH`).
  - `find_hf()` (same search order as `lib/run-model-vllm.sh`).
  - `run_omlx_backend()`:
    1. Check `OMLX_UNAME_S == Darwin` and `OMLX_UNAME_M == arm64` -> else error & exit `1`.
    2. Call `profile_resolve_omlx` and `profile_apply_omlx_defaults`.
    3. Resolve `omlx_home="${OMLX_HOME:-"$HOME/.omlx"}"`, `omlx_home="${omlx_home/#\~/$HOME}"`, `omlx_model_dir="${OMLX_MODEL_DIR:-"${omlx_home}/run-model-dir"}"`, `omlx_cache_dir="${paged_ssd_cache_dir:-"${omlx_home}/cache"}"`, expanding `~`.
    4. Resolve `model` / `local_model_dir` (same HF repo vs local-dir detection and `.download-complete` sentinel as `lib/run-model-vllm.sh`). Reject `--download-only` on local directory.
    5. Handle `--download-only` (`dry_run` prints `hf download ...`, live downloads & exits `0`).
    6. Check `OMLX_BIN` executable when `dry_run != "true"` -> else `Error: omlx not found. Please run: EXTENDED_BOOTSTRAP=true bin/configure-omlx` and exit `1`.
    7. Stage `${omlx_model_dir}/${omlx_model_id} -> ${local_model_dir}` (cleaning stale symlinks in `${omlx_model_dir}`) and update `${omlx_home}/model_settings.json` atomically via `$(find_python)` when `dry_run != "true"`.
    8. Build `cmd_args=(serve --base-path "${omlx_home}" --model-dir "${omlx_model_dir}" --host "${host}" --port "${port}")`; add `--no-cache` or `--paged-ssd-cache-dir "${omlx_cache_dir}" --hot-cache-max-size "${hot_cache_max_size}"`; add `--api-key "${api_key}"` if non-empty.
    9. If `dry_run == "true"`, call `print_redacted_cmd "${OMLX_BIN}" "${cmd_args[@]}" "${extra_args[@]}"` and exit `0`. Otherwise `exec "${OMLX_BIN}" "${cmd_args[@]}" "${extra_args[@]}"`.

- [ ] **Step 4: Run `bash tests/test_omlx.sh` and `bash tests/test_run_model.sh` to verify pass**

Run: `bash tests/test_omlx.sh && bash tests/test_run_model.sh`
Expected: All assertions PASS, exit code 0.

- [ ] **Step 5: Commit Task 3**

```bash
git add lib/models/medium.sh lib/run-model-omlx.sh tests/test_omlx.sh
git commit -m "feat: add bin/run-model medium --omlx backend and tests"
```

---

### Task 4: `lib/whisper_server.py` Bearer Auth & `tests/test_whisper_server.py`

**Files:**
- Modify: `lib/whisper_server.py`
- Modify: `tests/test_whisper_server.py`

**Interfaces:**
- Modifies `parse_args()` in `lib/whisper_server.py` to add `--api-key` (default `os.getenv("JZALESKI_AI_TOOLS_API_KEY") or ""`).
- Modifies `WhisperRequestHandler` (`do_GET`, `do_POST`) to verify `Authorization: Bearer <key>` via `hmac.compare_digest` on `/v1/models` and `/v1/audio/transcriptions` whenever `current_api_key` is non-empty, leaving `/health` (and `/`, `/healthz`) open.

- [ ] **Step 1: Write failing Whisper auth tests in `tests/test_whisper_server.py`**

Add tests covering:
- `parse_args()` reads `JZALESKI_AI_TOOLS_API_KEY` and `--api-key` CLI override.
- When `ws.current_api_key = "secret-key-1234567890abcdef12345678"`:
  - `GET /health` returns `200` without `Authorization` header.
  - `GET /v1/models` without `Authorization` or with wrong Bearer token returns `401` (`{"error": "Unauthorized"}`).
  - `GET /v1/models` with `Authorization: Bearer secret-key-1234567890abcdef12345678` returns `200`.
  - `POST /v1/audio/transcriptions` without valid Bearer token returns `401` before reading body.

- [ ] **Step 2: Run `python3 -m unittest tests/test_whisper_server.py` to verify failure**

Run: `python3 -m unittest tests/test_whisper_server.py`
Expected: FAIL on new auth tests.

- [ ] **Step 3: Implement Bearer auth in `lib/whisper_server.py`**

- Import `hmac`.
- Add module-level `current_api_key = ""`.
- Add `--api-key` to `parse_args()` defaulting to `os.getenv("JZALESKI_AI_TOOLS_API_KEY") or ""`. Set `current_api_key = args.api_key` in `main()`.
- Add `_is_authorized(self) -> bool` on `WhisperRequestHandler`: returns `True` if `not current_api_key`; otherwise parses `Authorization` header (`Bearer <token>`), uses `hmac.compare_digest(token, current_api_key)`.
- Enforce `_is_authorized()` on `/v1/models` / `/models` in `do_GET`, and at the start of `do_POST` (returning `401` `{"error": "Unauthorized"}` on failure). Keep `/health`, `/`, `/healthz` open.

- [ ] **Step 4: Run `python3 -m unittest tests/test_whisper_server.py` to verify pass**

Run: `python3 -m unittest tests/test_whisper_server.py`
Expected: PASS.

- [ ] **Step 5: Commit Task 4**

```bash
git add lib/whisper_server.py tests/test_whisper_server.py
git commit -m "feat: add JZALESKI_AI_TOOLS_API_KEY Bearer auth to Whisper server"
```

---

### Task 5: `bin/test-model` Bearer Auth & `tests/test_model_smoke.py`

**Files:**
- Modify: `bin/test-model`
- Modify: `tests/test_model_smoke.py`

**Interfaces:**
- Modifies `parse_args()` in `bin/test-model` to accept `--api-key` (default `os.getenv("JZALESKI_AI_TOOLS_API_KEY", "")`).
- Attaches `Authorization: Bearer <api_key>` to `http_json()` and `check_streaming()` requests whenever `api_key` is non-empty.

- [ ] **Step 1: Write failing auth smoke tests in `tests/test_model_smoke.py`**

Extend `MockServerState` / `MockHandler` with optional `expected_api_key`: when set, reject any `/v1/*` request lacking exact `Authorization: Bearer <expected_api_key>` with HTTP `401`. Add tests:
- `test_llm_auth_with_env_var`: `JZALESKI_AI_TOOLS_API_KEY` set passes all checks (including `streaming` SSE!).
- `test_llm_auth_with_cli_flag_overrides_env`: `--api-key` overrides `JZALESKI_AI_TOOLS_API_KEY` and passes.
- `test_llm_auth_missing_or_wrong_key_fails`: missing/wrong key fails cleanly with non-zero exit code and `HTTP 401`.
- `test_transcription_auth_with_env_var`: `transcription` target with `expected_api_key` passes with `JZALESKI_AI_TOOLS_API_KEY` and fails without it.

- [ ] **Step 2: Run `python3 -m unittest tests/test_model_smoke.py` to verify failure**

Run: `python3 -m unittest tests/test_model_smoke.py`
Expected: FAIL (`--api-key` unrecognized / `HTTP 401` when mock requires auth).

- [ ] **Step 3: Implement `--api-key` / `JZALESKI_AI_TOOLS_API_KEY` support in `bin/test-model`**

- Add `--api-key` argument to `parse_args()` (`default=os.getenv("JZALESKI_AI_TOOLS_API_KEY", "")`, help `"Bearer API key (default: JZALESKI_AI_TOOLS_API_KEY)"`).
- Thread `api_key: str = ""` into `run_llm_suite()` and `run_transcription_suite()`.
- Compute `auth_headers = {"Authorization": f"Bearer {api_key}"} if api_key else {}` and merge into every `http_json(..., headers=...)` call and the `urllib.request.Request(..., headers={..., **auth_headers})` inside `check_streaming()`.

- [ ] **Step 4: Run `python3 -m unittest tests/test_model_smoke.py` to verify pass**

Run: `python3 -m unittest tests/test_model_smoke.py`
Expected: PASS.

- [ ] **Step 5: Commit Task 5**

```bash
git add bin/test-model tests/test_model_smoke.py
git commit -m "feat: add JZALESKI_AI_TOOLS_API_KEY Bearer auth to bin/test-model"
```

---

### Task 6: OpenCode `opencode.json` Auth Wiring & Contract Test

**Files:**
- Modify: `home/.config/opencode/opencode.json`
- Modify: `tests/test_opencode_agents_skills.py`

- [ ] **Step 1: Write failing contract assertion in `tests/test_opencode_agents_skills.py`**

In `TestOpencodeRepositoryContracts.test_opencode_json_tiered_local_providers` (`tests/test_opencode_agents_skills.py:946-965`), assert:
`self.assertEqual(provider["settings"].get("apiKey"), "{env:JZALESKI_AI_TOOLS_API_KEY}")`

- [ ] **Step 2: Run `python3 -m unittest tests/test_opencode_agents_skills.py` to verify failure**

Run: `python3 -m unittest tests/test_opencode_agents_skills.py`
Expected: FAIL (`None != '{env:JZALESKI_AI_TOOLS_API_KEY}'`).

- [ ] **Step 3: Update `home/.config/opencode/opencode.json`**

Add `"apiKey": "{env:JZALESKI_AI_TOOLS_API_KEY}"` inside `"settings"` for `local-high`, `local-medium`, `local-low`, and `local-text`.

- [ ] **Step 4: Run `python3 -m unittest tests/test_opencode_agents_skills.py` to verify pass**

Run: `python3 -m unittest tests/test_opencode_agents_skills.py`
Expected: PASS.

- [ ] **Step 5: Commit Task 6**

```bash
git add home/.config/opencode/opencode.json tests/test_opencode_agents_skills.py
git commit -m "feat: wire JZALESKI_AI_TOOLS_API_KEY into OpenCode local providers"
```

---

### Task 7: Documentation Updates (`README.md` & `AGENTS.md`)

**Files:**
- Modify: `README.md`
- Modify: `AGENTS.md`

- [ ] **Step 1: Update `README.md` and `AGENTS.md`**

Update both files accurately to document:
- `bin/configure-omlx` (`EXTENDED_BOOTSTRAP=true`, Darwin Apple Silicon `arm64` source build of `jundot/omlx`, `~/.local/share/omlx/venv`, `~/.local/bin/omlx` symlink, Linux no-op) and `bin/install-dependencies` (no longer installs Homebrew `llama.cpp`).
- `bin/run-model medium --omlx`, `lib/run-model-omlx.sh`, `lib/auth.sh`, `tests/test_omlx.sh`, and oMLX flags/env vars (`OMLX_HOME`, `OMLX_MODEL_DIR`, `OMLX_CACHE_DIR`, `OMLX_HOT_CACHE_MAX_SIZE`, `THINKING_BUDGET`, `--no-cache`, `--thinking-budget`, `--hot-cache-max-size`, `--paged-ssd-cache-dir`, `--api-key`, `--no-auth`).
- `JZALESKI_AI_TOOLS_API_KEY` (32–64 chars in `~/.jzaleskirc-overrides`) across `llama-server`, `vllm`, `omlx`, `whisper_server.py`, `bin/test-model`, and `opencode.json` (`{env:JZALESKI_AI_TOOLS_API_KEY}`), plus remediation messages when backend binaries are absent.
- Test command list including `bash tests/test_omlx.sh`.

- [ ] **Step 2: Run full test suite**

Run:
```bash
bash tests/test_run_model.sh && bash tests/test_vllm.sh && bash tests/test_omlx.sh && bash tests/test_opencode_wrapper.sh && python3 -m unittest discover -s tests
```
Expected: All suites PASS with exit code 0.

- [ ] **Step 3: Commit Task 7**

```bash
git add README.md AGENTS.md
git commit -m "docs: document oMLX backend, source bootstrap, and JZALESKI_AI_TOOLS_API_KEY"
```

---

## Parallel Dispatch Analysis

### Batch 1 (independent — dispatch together):
- **Task 1** (`lib/auth.sh`, `bin/run-model`, `lib/run-model-llama-dot-cpp.sh`, `lib/run-model-vllm.sh`, `lib/run-model-whisper.sh`, `tests/test_run_model.sh`, `tests/test_vllm.sh`)
- **Task 2** (`bin/install-dependencies`, `bin/configure-omlx`, `bin/bootstrap`, `tests/test_omlx.sh`)
- **Task 4** (`lib/whisper_server.py`, `tests/test_whisper_server.py`)
- **Task 5** (`bin/test-model`, `tests/test_model_smoke.py`)
- **Task 6** (`home/.config/opencode/opencode.json`, `tests/test_opencode_agents_skills.py`)
  *Rationale:* Disjoint file sets across all 5 tasks; zero merge or runtime conflicts.

### Batch 2 (depends on Task 1 + Task 2):
- **Task 3** (`lib/models/medium.sh`, `lib/run-model-omlx.sh`, `tests/test_omlx.sh`)
  *Rationale:* Requires `bin/run-model` + `lib/auth.sh` (Task 1) and `bin/configure-omlx` + initial `tests/test_omlx.sh` (Task 2).

### Batch 3 (depends on Batch 1 + Batch 2):
- **Task 7** (`README.md`, `AGENTS.md`)
  *Rationale:* Documents final verified flags, file paths, and test suite commands.
