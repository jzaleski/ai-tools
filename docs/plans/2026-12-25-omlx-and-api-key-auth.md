# Keyless oMLX Backend & `EXTENDED_BOOTSTRAP` Parity Implementation Plan

> **For agentic workers:** Use skills/coder to implement each task. Read the full task description — don't summarize or skip steps.

**Goal:** Add source-built Apple Silicon oMLX support (`bin/configure-omlx`, `bin/run-model medium --omlx`) running keyless on both loopback and non-loopback binds (via oMLX `allow_unauthenticated_inference: true` + ephemeral server key on non-loopback), remove redundant Homebrew `llama.cpp` from `bin/install-dependencies`, and ensure all backends emit clear missing-binary remediation errors.

**Architecture:** `bin/configure-omlx` mirrors `bin/configure-vllm` behind `EXTENDED_BOOTSTRAP=true` (Darwin `arm64` only, Linux no-op). `lib/run-model-omlx.sh` + `lib/models/medium.sh` serve `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` on port `8080` under `jzaleski/medium` while sharing weights with `medium --vllm`. All other backends (`llama.cpp`, `vllm`, `whisper`), `bin/test-model`, and `home/.config/opencode/opencode.json` stay keyless.

**Tech Stack:** Bash (`#!/usr/bin/env bash`, `set -e;`), Python 3.12 stdlib (`json`, `secrets`, `os`, `tempfile`), `omlx` (`jundot/omlx`).

**Spec:** `docs/specs/2026-12-25-omlx-and-api-key-auth-design.md`

## Global Constraints

- **Platform scope (oMLX):** `bin/configure-omlx` and `bin/run-model medium --omlx` apply only to macOS (`Darwin`) on Apple Silicon (`arm64`). `bin/configure-omlx` no-ops with exit `0` and zero side effects on Linux and non-`arm64` macOS.
- **Bash style:** `#!/usr/bin/env bash`, `set -e;`, quoted variable expansions `"${VAR:-default}"`, `repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"`.
- **Keyless client experience:** No `JZALESKI_AI_TOOLS_API_KEY`, `--api-key`, or `--no-auth` flags in `bin/run-model`, `bin/test-model`, `lib/whisper_server.py`, or `opencode.json`.
- **No regressions:** `tests/test_run_model.sh`, `tests/test_vllm.sh`, `tests/test_omlx.sh`, `tests/test_opencode_wrapper.sh`, and `python3 -m unittest discover -s tests` must all pass.

---

### Task 1: `bin/run-model`, `lib/run-model-llama-dot-cpp.sh`, and `tests/test_run_model.sh` Cleanup
- Remove `lib/auth.sh` sourcing, `--api-key`, and `--no-auth` from `bin/run-model`, keeping `--omlx`, `--thinking-budget`, `--hot-cache-max-size`, `--paged-ssd-cache-dir`, `--no-cache`, and `--omlx` validation/dispatch.
- Keep `lib/run-model-llama-dot-cpp.sh` clean of `--api-key`/`auth.sh` while retaining the missing-binary remediation error (`Error: ${target_name} not found. Please run: EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp (or brew install llama.cpp).`).
- Keep `tests/test_run_model.sh` covering `--omlx` CLI validation and missing-binary remediation (without `Test 33*` API-key auth tests).

### Task 2: `bin/install-dependencies`, `bin/configure-omlx`, `bin/bootstrap`, and `lib/models/medium.sh`
- Already implemented: `bin/install-dependencies` removes `llama.cpp`, `bin/bootstrap` invokes `configure-omlx`, `bin/configure-omlx` builds `jundot/omlx` from source on Darwin `arm64`, and `lib/models/medium.sh` defines `omlx` profile defaults.

### Task 3: Keyless & Hardened `lib/run-model-omlx.sh` + `tests/test_omlx.sh`
- Remove `lib/auth.sh` dependency from `lib/run-model-omlx.sh`.
- Validate `-m` HF repo IDs against `..` / `.` traversal segments (`org/../../etc` rejected with exit `1`).
- Canonicalize local model directory paths (`local_model_dir="$(cd "${local_model_dir}" && pwd -P)"`) before deriving `omlx_model_id` / creating the symlink in `${omlx_model_dir}`.
- Inspect both `host` and any `--host`/`-H` flag in `extra_args` for loopback vs non-loopback classification:
  - Loopback-only: launch `omlx serve` with no `--api-key` and without modifying `settings.json`.
  - Non-loopback: on live run, atomically ensure `${omlx_home}/settings.json` sets `auth.skip_api_key_verification = false` and `auth.allow_unauthenticated_inference = true` (preserving other keys and any existing `auth.api_key`, failing fast on invalid JSON, backing up only on change); if no `auth.api_key` exists in `settings.json` and neither `OMLX_API_KEY` nor `--api-key` in `extra_args` is set, pass an ephemeral 64-char hex `--api-key` on `exec` (`[EPHEMERAL]` in `--dry-run` output).
- Update `tests/test_omlx.sh` for keyless loopback, keyless non-loopback (`settings.json` `allow_unauthenticated_inference: true` + ephemeral key, including `-- --host 0.0.0.0`), relative `-m ./local-dir` canonicalization, `..` traversal rejection, and 3-backend coexistence (`Test 15`).

### Task 4: Documentation Updates (`README.md` & `AGENTS.md`)
- Update `README.md` and `AGENTS.md` to remove `JZALESKI_AI_TOOLS_API_KEY` / `lib/auth.sh` / `--api-key` / `--no-auth`, and document keyless `--omlx` (including automatic `allow_unauthenticated_inference: true` on non-loopback binds), `bin/configure-omlx`, `bin/install-dependencies` cleanup, side-by-side 3-backend coexistence, and `bash tests/test_omlx.sh`.
