# macOS Apple Silicon vLLM Support (`vllm-metal`) & Modular `run-model` Backends Implementation Plan

> **For agentic workers:** Use skills/coder to implement each task. Read the full task description — don't summarize or skip steps.

**Goal:** Extend `bin/configure-vllm` and `bin/run-model multi --vllm` to macOS Apple Silicon via source-built `vllm-metal` on Python `3.12.16`, while refactoring `bin/run-model` into an orchestrator delegating to per-backend scripts under `lib/`.

**Architecture:** `bin/configure-vllm` adds a `Darwin` (`arm64`) source-build branch mirroring `bin/configure-llama-dot-cpp` (cloning `vllm-project/vllm-metal`, installing the paired `vllm` macOS arm64 core wheel + editable `vllm-metal[build]` + Torch pins into `~/.local/share/vllm/venv`, compiling Metal/NAX shaders, and symlinking `~/.local/bin/vllm`) plus venv Python-mismatch recreation on both platforms. `bin/run-model` remains the sole public CLI entrypoint and sources `lib/run-model-llama-dot-cpp.sh`, `lib/run-model-vllm.sh`, or `lib/run-model-whisper.sh`, where `lib/run-model-vllm.sh` selects the Linux Spark (`NVFP4A16`) or Darwin Metal (`mlx-community/Qwen4-35B-A3B-oQ4e-mtp` + fetched chat template) profile automatically.

**Tech Stack:** Bash (`#!/usr/bin/env bash`, `set -e;`), Python 3.12.16 (`pyenv`, `venv`, `pip`), `git`, `cmake`, Xcode Metal toolchain (`xcrun metal`), Hugging Face CLI (`hf`), `vllm` / `vllm-metal`.

**Spec:** `docs/specs/2026-12-16-vllm-macos-design.md`

## Global Constraints

- Bash scripts use `#!/usr/bin/env bash`, `set -e;`, quoted variable expansions `"${VAR:-default}"`, and repo-root-relative path resolution (`repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"`).
- Compatible with macOS stock `/bin/bash` (3.2) and Linux bash.
- `.default-python-version` is pinned to `3.12.16`.
- `bin/configure-vllm` stays gated by `EXTENDED_BOOTSTRAP=true`; `--dry-run`, unset `EXTENDED_BOOTSTRAP`, non-`arm64` Darwin, missing-CUDA Linux, and unsupported OSes must exit 0 with zero filesystem or network side effects.
- `bin/configure-vllm --resolve-spec` must remain functional offline from any host (Linux CUDA wheel resolver unchanged).
- `bin/configure-vllm` accepts Python `>=3.11,<3.15` on Linux and `>=3.12,<3.14` + native `arm64` on Darwin.
- `bin/run-model` remains the only public model launcher in `bin/`; internal backend modules live in `lib/run-model-*.sh`.
- Model cache paths stay under `${MODELS_DIR}/<hf-namespace>/<model-name>` with zero collisions (`primitive-ai/Qwen4-35B-A3B-NVFP4A16` on Linux, `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` on Darwin with `tokenizer-compat/chat_template.jinja` co-located inside it).
- Existing Linux/CUDA `bin/configure-vllm` and `bin/run-model multi --vllm` behavior, defaults, and flags remain 100% backwards-compatible.
- No Homebrew formulas/taps for `vllm-metal`, no `uv` runtime dependency.

## Review Focus

1. **Stale `.download-complete` without chat template on Darwin:** A checkpoint directory containing `.download-complete` but missing `tokenizer-compat/chat_template.jinja` must still fetch the chat template before launching `vllm`, and abort without launching `vllm` if the template download fails (pinned in Task 2, Test 15g).
2. **Existing venv Python `major.minor` mismatch (3.14 → 3.12 migration):** Re-running `bin/configure-vllm` when `${VLLM_VENV_DIR}/bin/python` reports a different `major.minor` than the active Python must remove and recreate `${VLLM_VENV_DIR}` rather than reusing the stale venv (pinned in Task 1, Test 7h).
3. **Missing or malformed `.github/vllm-release-tag.commit` on Darwin source build:** `bin/configure-vllm` must fail fast with exit 1 and a stderr message naming `.github/vllm-release-tag.commit` and `VLLM_WHEEL_URL` instead of passing a broken URL to `pip` (pinned in Task 1, Test 7i).
4. **Custom model override (`-m`) on Darwin:** Passing `-m <other-hf-repo>` or `-m /local/dir` must NOT download `Qwen/Qwen4-35B-A3B`'s chat template or emit a nonexistent `--chat-template` path; `--chat-template` is only passed for the default `oQ4e-mtp` checkpoint, explicit `VLLM_CHAT_TEMPLATE`, or an existing `chat_template.jinja` inside the custom local dir (pinned in Task 2, Test 14b).
5. **JSON and spaces in `-- <extra args>` through `bin/run-model` → `lib/run-model-*.sh`:** Arguments containing spaces and JSON quotes passed after `--` must survive dispatch intact without word-splitting (pinned in Task 2, Test 12c + `tests/test_run_model.sh`).

---

### Task 1: Python `3.12.16` Default & `bin/configure-vllm` Darwin Source Build

**Files:**
- Modify: `.default-python-version:1`
- Modify: `bin/configure-vllm:1-543`
- Test: `tests/test_vllm.sh:95-552`

**Interfaces:**
- Consumes: `HOME`, `EXTENDED_BOOTSTRAP`, `VLLM_VENV_DIR`, `VLLM_PYTHON`, `VLLM_WHEEL_URL`, `VLLM_VERSION`, `VLLM_USE_NIGHTLY`, `VLLM_NIGHTLY_INDEX_URL`, `VLLM_PYPI_JSON_URL`, `VLLM_SKIP_FLASHINFER_KERNELS`, `VLLM_UNAME_S`, `VLLM_UNAME_M`, `VLLM_FORCE_CUDA`
- Produces:
  - `.default-python-version` containing `3.12.16`
  - `bin/configure-vllm` supporting `Linux` (CUDA) and `Darwin` (`arm64`, source-built `vllm-metal`) with new env vars:
    - `VLLM_METAL_DIR` (default: `$HOME/src/vllm-project/vllm-metal`)
    - `VLLM_METAL_REPO_URL` (default: `https://github.com/vllm-project/vllm-metal.git`)
    - `VLLM_METAL_BRANCH` (default: `main`)
    - `MACOSX_DEPLOYMENT_TARGET` (default: `15.0`)
    - `VLLM_SKIP_METAL_BUILD` (default: unset; `"true"` skips `xcrun metal` / `vllm_metal.metal.build`)
  - Helper functions inside `bin/configure-vllm`: `normalize_path <path>`, `validate_python_version <py_bin> <os_type>`, `ensure_venv <venv_dir> <py_bin>`, `read_vllm_metal_core_wheel_url <metal_dir>`, `ensure_metal_toolchain`

- [ ] **Step 1: Write failing Section 1 tests in `tests/test_vllm.sh`**

Update Test 4 and add Tests 1b, 4b, 4c, 7f, 7g, 7h, 7i in Section 1 of `tests/test_vllm.sh` (keep all existing Linux tests and all `--resolve-spec` Fixture A–I2 tests intact):

1. **Test 1b (`.default-python-version`):** Assert `.default-python-version` equals `3.12.16`.
2. **Test 3 (`--help`):** Add assertions that `bin/configure-vllm --help` mentions `VLLM_METAL_DIR` and `macOS`.
3. **Test 4 (Darwin gates — zero side effects):**
   - `EXTENDED_BOOTSTRAP="" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64` → exit 0, output contains `EXTENDED_BOOTSTRAP is not set`, creates none of `.bashrc`, `.zshrc`, `.local/share/vllm`, `.local/bin`, `src/vllm-project`.
   - **Test 4b:** `EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=x86_64` → exit 0, output contains `Apple Silicon`, creates none of `.bashrc`, `.zshrc`, `.local/share/vllm`, `.local/bin`, `src/vllm-project`.
   - **Test 4c:** `EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=FreeBSD` → exit 0, output contains `Linux` and `macOS`, creates none of the above paths.
4. **Test 7f (Darwin `arm64` `--dry-run` + `VLLM_METAL_DIR` normalization):**
   - Using a stub `fake_py312` printing `3 12 arm64`:
     - `EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 VLLM_PYTHON="${fake_py312}" "${CONFIGURE_VLLM}" --dry-run` → exit 0, output contains `vllm-metal`, `${darwin_dry_home}/src/vllm-project/vllm-metal`, `${darwin_dry_home}/.local/share/vllm/venv`, `${darwin_dry_home}/.local/bin/vllm`, and creates none of `.bashrc`, `.zshrc`, `.local/share/vllm`, `.local/bin`, `src/vllm-project`.
     - With `VLLM_METAL_DIR="~/custom-vllm-metal"` → output contains `${darwin_dry_home}/custom-vllm-metal`.
     - With relative `VLLM_METAL_DIR="rel-vllm-metal"` from `${TEST_TMP_DIR}` → output contains `${TEST_TMP_DIR}/rel-vllm-metal`.
5. **Test 7g (Darwin Python version & arch validation):**
   - `fake_py314` printing `3 14 arm64` on `VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64` → exit 1, stderr/output contains `>= 3.12, < 3.14` and `bin/configure-python`.
   - `fake_py311` printing `3 11 arm64` on `VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64` → exit 1, stderr/output contains `>= 3.12, < 3.14`.
   - `fake_py312_x86` printing `3 12 x86_64` on `VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64` → exit 1, stderr/output contains `arm64`.
   - Verify `fake_py314` STILL passes on `VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true --dry-run` (exit 0).
6. **Test 7h (Stubbed Darwin end-to-end source build + venv Python `major.minor` mismatch recreation):**
   - Create a local git repo at `${TEST_TMP_DIR}/fake-vllm-metal-origin` on branch `main` containing `.github/vllm-release-tag.commit` (`v0.35.0`) and `vllm_metal/requirements-torch.txt` (`torch==2.16.0.dev20261130`).
   - Create a stub Python (`fake_py312_builder`) that:
     - On `-c` containing `version_info`: prints `3 12 arm64`.
     - On `-m venv <dir>`: creates `<dir>/bin/python` (echoing `3 12`), `<dir>/bin/pip` (appending `$*` to `${STUB_PIP_LOG}`), and `<dir>/bin/vllm` (printing `0.35.0-stub`).
   - Pre-seed `${e2e_home}/.local/share/vllm/venv/bin/python` echoing `3 14` plus a marker file `${e2e_home}/.local/share/vllm/venv/STALE_314_MARKER`.
   - Run `HOME="${e2e_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 VLLM_PYTHON="${fake_py312_builder}" VLLM_METAL_REPO_URL="file://${TEST_TMP_DIR}/fake-vllm-metal-origin" VLLM_SKIP_METAL_BUILD=true "${CONFIGURE_VLLM}"`.
   - Assert:
     - Exit 0.
     - Output mentions recreating venv (`3.14` → `3.12`) and `STALE_314_MARKER` no longer exists.
     - `${e2e_home}/src/vllm-project/vllm-metal/.git` exists.
     - `${STUB_PIP_LOG}` contains in order:
       1. `install --upgrade pip`
       2. `install --upgrade https://github.com/vllm-project/vllm/releases/download/v0.35.0/vllm-0.35.0%2Bcpu-cp38-abi3-macosx_11_0_arm64.whl`
       3. `install --upgrade -e ${e2e_home}/src/vllm-project/vllm-metal[build]`
       4. `install --upgrade -r ${e2e_home}/src/vllm-project/vllm-metal/vllm_metal/requirements-torch.txt`
     - `${e2e_home}/.local/bin/vllm` symlink exists and points to `${e2e_home}/.local/share/vllm/venv/bin/vllm`.
     - Re-running with existing matching `3.12` venv reuses it (output contains `Using existing vLLM virtual environment`).
7. **Test 7i (Malformed `.github/vllm-release-tag.commit` fails fast):**
   - Local git repo on branch `main` with `.github/vllm-release-tag.commit` containing `not-a-valid-tag`.
   - Run stubbed Darwin `configure-vllm` → exit 1, stderr contains `vllm-release-tag.commit` and `VLLM_WHEEL_URL`, and `${STUB_PIP_LOG}` has no `not-a-valid-tag` install.

- [ ] **Step 2: Run `tests/test_vllm.sh` to verify new tests fail**

Run: `bash tests/test_vllm.sh`
Expected: FAIL on Tests 1b, 3, 4/4b/4c, 7f, 7g, 7h, 7i.

- [ ] **Step 3: Update `.default-python-version` to `3.12.16`**

Replace `3.14.3` with `3.12.16` in `.default-python-version`.

- [ ] **Step 4: Implement Darwin source build & venv mismatch recreation in `bin/configure-vllm`**

Modify `bin/configure-vllm` with:
1. Updated `print_help()` documenting Linux/CUDA and macOS Apple Silicon (`vllm-metal` source build) plus `VLLM_METAL_DIR`, `VLLM_METAL_REPO_URL`, `VLLM_METAL_BRANCH`, `MACOSX_DEPLOYMENT_TARGET`, and `VLLM_SKIP_METAL_BUILD`.
2. `normalize_path <raw_path>` extracting the existing `~` / relative / `./` / trailing-slash logic so both `VLLM_VENV_DIR` and `VLLM_METAL_DIR` normalize identically.
3. `validate_python_version <py_bin> <os_type>`:
   - Queries `sys.version_info[0], sys.version_info[1], platform.machine()` (tolerating 2-token output from legacy stubs like `fake-python-3.10`).
   - On `Darwin`: requires `py_major == 3 && py_minor >= 12 && py_minor < 14` (error message includes `(requires >= 3.12, < 3.14)` and `Please run bin/configure-python.`), and if `py_arch` is non-empty and `!= "arm64"`, exits 1 with `arm64` error pointing to `bin/configure-python`.
   - On `Linux` (default): keeps existing `>= 3.11, < 3.15` check unchanged.
4. `ensure_venv <venv_dir> <py_bin>`:
   - Queries target `major.minor` from `<py_bin>`.
   - If `<venv_dir>/bin/python` exists, queries its `major.minor`; on mismatch, logs `"Existing vLLM virtual environment at ${venv_dir} uses Python ${venv_mm:-unknown}, expected ${target_mm}; recreating..."` and runs `rm -rf "${venv_dir}"`.
   - Creates `<venv_dir>` via `"${py_bin}" -m venv "${venv_dir}"` when missing; otherwise logs `"Using existing vLLM virtual environment at ${venv_dir} ..."`.
5. `read_vllm_metal_core_wheel_url <metal_dir>`:
   - Returns `${VLLM_WHEEL_URL}` verbatim if set.
   - Reads `${metal_dir}/.github/vllm-release-tag.commit`, strips whitespace, validates `^v[0-9]+\.[0-9]+\.[0-9]+([.-].*)?$`. On missing/invalid file, prints stderr error mentioning `.github/vllm-release-tag.commit` and `VLLM_WHEEL_URL` and exits 1.
   - Outputs `https://github.com/vllm-project/vllm/releases/download/${release_tag}/vllm-${release_tag#v}%2Bcpu-cp38-abi3-macosx_11_0_arm64.whl`.
6. `ensure_metal_toolchain`:
   - Trial-compiles `[[kernel]] void _t() {}` into a temp `.metallib` via `xcrun -sdk macosx metal`; if that fails, runs `xcodebuild -downloadComponent MetalToolchain` and re-trials; cleans up temp dir; exits 1 with clear message if still unavailable.
7. Gate ordering after `--resolve-spec` handling:
   - Gate 1: `os_type` must be `Linux` or `Darwin`; otherwise print `"vLLM setup is only supported on Linux (NVIDIA CUDA) and macOS (Apple Silicon) (detected ${os_type}), skipping."` and exit 0 (zero side effects).
   - Gate 2: `EXTENDED_BOOTSTRAP` must be non-empty; otherwise print `"EXTENDED_BOOTSTRAP is not set, skipping vLLM setup."` and exit 0 (zero side effects).
   - `Linux` branch: identical to existing Linux flow, calling `ensure_venv "${VLLM_VENV_DIR}" "${python_bin}"` so venv Python mismatches recreate cleanly on Spark too.
   - `Darwin` branch:
     - Gate 3: `arch_type="${VLLM_UNAME_M:-"$(uname -m 2>/dev/null || echo "unknown")"}"`; if `!= "arm64"`, print `"vLLM Metal setup requires Apple Silicon (arm64; detected ${arch_type}), skipping."` and exit 0 (zero side effects).
     - Source pyenv (PATH-only on `--dry-run`, `rc4/pyenv.bash` otherwise), `find_python`, `validate_python_version "${python_bin}" "Darwin"`.
     - Normalize `VLLM_VENV_DIR` and `VLLM_METAL_DIR` (default `$HOME/src/vllm-project/vllm-metal`).
     - If `dry_run == "true"`: print planned macOS `vllm-metal` source-build summary (Python binary, `vllm-metal` source dir + repo/branch, virtualenv dir, core wheel mode, Metal native build plan, symlink) and exit 0.
     - Require `git` and `cmake`.
     - Configure `.jzaleskirc` in `~/.bashrc` and `~/.zshrc`.
     - Clone `${VLLM_METAL_REPO_URL}` (branch `${VLLM_METAL_BRANCH}`) to `${VLLM_METAL_DIR}` if `${VLLM_METAL_DIR}/.git` missing; else `git -C "${VLLM_METAL_DIR}" fetch origin "${VLLM_METAL_BRANCH}" || true` and fast-forward pull when on `${VLLM_METAL_BRANCH}`.
     - Resolve `vllm_core_url="$(read_vllm_metal_core_wheel_url "${VLLM_METAL_DIR}")"` BEFORE mutating/installing pip packages so malformed tag fails fast.
     - Call `ensure_venv "${VLLM_VENV_DIR}" "${python_bin}"`, upgrade `pip`, then run in exact order:
       1. `"${VLLM_VENV_DIR}/bin/pip" install --upgrade "${vllm_core_url}"`
       2. `"${VLLM_VENV_DIR}/bin/pip" install --upgrade -e "${VLLM_METAL_DIR}[build]"`
       3. If `[ -f "${VLLM_METAL_DIR}/vllm_metal/requirements-torch.txt" ]`: `"${VLLM_VENV_DIR}/bin/pip" install --upgrade -r "${VLLM_METAL_DIR}/vllm_metal/requirements-torch.txt"`
     - Unless `VLLM_SKIP_METAL_BUILD == "true"`: run `ensure_metal_toolchain`, then with `MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-15.0}"` run `"${VLLM_VENV_DIR}/bin/python" -c "from vllm_metal.metal.build import require_nax_sdk; require_nax_sdk()"` and `"${VLLM_VENV_DIR}/bin/python" -m vllm_metal.metal.build`.
     - Symlink `$HOME/.local/bin/vllm -> ${VLLM_VENV_DIR}/bin/vllm` and run `"$HOME/.local/bin/vllm" --version || true`.

- [ ] **Step 5: Run tests to verify all pass**

Run: `bash tests/test_vllm.sh`
Expected: `Failed: 0`, exit code 0.

- [ ] **Step 6: Commit**

```bash
git add .default-python-version bin/configure-vllm tests/test_vllm.sh
git commit -m "feat(vllm): add macOS Apple Silicon source build in configure-vllm and pin Python 3.12.16"
```

---

### Task 2: Split `bin/run-model` into `lib/run-model-*.sh` & Add Darwin `vllm-metal` Profile

**Files:**
- Create: `lib/run-model-llama-dot-cpp.sh`
- Create: `lib/run-model-vllm.sh`
- Create: `lib/run-model-whisper.sh`
- Modify: `bin/run-model:1-1031`
- Test: `tests/test_vllm.sh:553-935`
- Test (regression): `tests/test_run_model.sh`

**Interfaces:**
- Consumes (set by `bin/run-model` before sourcing any `lib/run-model-*.sh`):
  - Globals: `repo_root`, `MODELS_DIR`, `purpose`, `quantization`, `host`, `host_cli`, `port`, `port_cli`, `model`, `model_cli`, `ctx_size`, `ctx_size_set`, `n_gpu_layers`, `threads`, `temp`, `top_k`, `top_p`, `min_p`, `jinja`, `flash_attn`, `speculative`, `spec_type`, `draft_model`, `draft_model_cli`, `draft_max`, `chat_template_kwargs`, `device`, `device_cli`, `cli_mode`, `dry_run`, `use_vllm`, `gpu_memory_utilization`, `download_only`, `extra_args` (array), `load_mode`, `reasoning`, `reasoning_effort`, `ubatch_size`, `metrics`, `slots`, `verbosity`
  - Shared helper functions defined in `bin/run-model`: `find_binary <name>`, `find_python`, `require_model <file> <repo> [hf_filename]`, `require_split_model <base_file> <repo> <hf_base> [num_parts]`
- Produces:
  - `lib/run-model-whisper.sh` defining `run_whisper_backend`
  - `lib/run-model-llama-dot-cpp.sh` defining `run_llama_dot_cpp_backend`
  - `lib/run-model-vllm.sh` defining `find_vllm`, `find_hf`, `run_vllm_backend` and honoring `VLLM_UNAME_S`, `VLLM_UNAME_M`, `VLLM_TOOL_CALL_PARSER`, `VLLM_REASONING_PARSER`, `VLLM_CHAT_TEMPLATE`, `VLLM_USE_RUST_FRONTEND`, `VLLM_ENGINE_READY_TIMEOUT_S`, `VLLM_VENV_DIR`, `VLLM_BIN`, `HF_BIN`

- [ ] **Step 1: Write failing Section 2 tests in `tests/test_vllm.sh`**

Update Section 2 of `tests/test_vllm.sh`:
1. Pin all existing Linux Spark assertions (Tests 10–16 where testing the Linux `NVFP4A16` profile) with `VLLM_UNAME_S=Linux` so they remain deterministic on both macOS and Linux.
2. Add **Test 10b (Darwin `arm64` `--dry-run` defaults):**
   - `env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S -u VLLM_TOOL_CALL_PARSER -u VLLM_REASONING_PARSER -u VLLM_CHAT_TEMPLATE MODELS_DIR="${default_models_dir}" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 "${RUN_MODEL}" multi --vllm --dry-run`
   - Assert exit 0; contains:
     - `VLLM_ENGINE_READY_TIMEOUT_S=1800`
     - `serve ${default_models_dir}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp`
     - `--served-model-name jzaleski/multi`
     - `--host 127.0.0.1`
     - `--port 8080`
     - `--trust-remote-code`
     - `--tensor-parallel-size 1`
     - `--max-model-len 65536`
     - `--gpu-memory-utilization 0.60`
     - `--enable-auto-tool-choice`
     - `--tool-call-parser qwen3_coder`
     - `--reasoning-parser qwen3`
     - `--chat-template ${default_models_dir}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp/tokenizer-compat/chat_template.jinja`
   - Assert NOT contains:
     - `VLLM_USE_RUST_FRONTEND=`
     - `--enable-prefix-caching`
     - `--disable-flashinfer-autotune`
     - `--kv-cache-dtype nvfp4`
     - `--attention-config.indexer_kv_dtype`
     - `--quantization-config`
     - `--speculative-config`
3. Add **Test 11b (Darwin dual-stack `HOST="0.0.0.0,::"` normalization):**
   - Assert `--host ::` and stderr normalization notice on `VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64`.
4. Add **Test 12c (Darwin CLI/env overrides + JSON/spaces in `-- <extra args>`):**
   - Pass `-p 8082 -c 131072 --gpu-memory-utilization 0.55` with `VLLM_TOOL_CALL_PARSER=qwen4 VLLM_REASONING_PARSER=qwen4 VLLM_CHAT_TEMPLATE=~/custom.jinja VLLM_USE_RUST_FRONTEND=1` and `-- --additional-config '{"kv_offload": false}' --max-num-seqs 4` under `VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 --dry-run` (and also verify stubbed exec receives `--additional-config` and `{"kv_offload": false}` as two exact args without splitting on spaces!).
   - Assert all overridden values and exact argv preservation.
5. Add **Test 14b (Darwin custom `-m` model override does NOT force Qwen4 chat template):**
   - `-m mlx-community/Qwen3.5-35B-A3B-4bit --dry-run` on Darwin → contains `serve ${local_models_root}/mlx-community/Qwen3.5-35B-A3B-4bit`, does NOT contain `--chat-template`.
   - `-m "${custom_local_dir}" --dry-run` where `${custom_local_dir}/chat_template.jinja` exists → contains `--chat-template ${custom_local_dir}/chat_template.jinja`.
   - `-m "${custom_local_dir_no_tpl}" --dry-run` where no template file exists → does NOT contain `--chat-template`.
6. Add **Test 15f (Darwin stubbed `hf` two-step download, sentinel, `--download-only`, and second-run skip):**
   - Update `stub_hf` so when invoked with `download <repo> <file> --local-dir <dir>` (single-file download), it creates `<dir>/<file>`.
   - First run on Darwin (`VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64`): invokes `hf download mlx-community/Qwen4-35B-A3B-oQ4e-mtp --local-dir ...` AND `hf download Qwen/Qwen4-35B-A3B tokenizer-compat/chat_template.jinja --local-dir ...`, writes `.download-complete`, invokes `vllm serve ... --chat-template .../tokenizer-compat/chat_template.jinja`.
   - Second run (both sentinel and chat template exist): skips `hf` completely, invokes `vllm serve`.
   - `--download-only` on Darwin: runs both `hf` downloads, writes `.download-complete`, does NOT invoke `vllm`.
   - `--download-only --dry-run` on Darwin: prints both `hf download` commands.
7. Add **Test 15g (Review Focus — stale `.download-complete` without chat template on Darwin):**
   - Pre-create `${stale_dir}/.download-complete` WITHOUT `tokenizer-compat/chat_template.jinja`.
   - Run Darwin `multi --vllm` with `stub_hf`: asserts `hf` downloads ONLY `Qwen/Qwen4-35B-A3B tokenizer-compat/chat_template.jinja`, creates the template, then launches `vllm`.
   - Repeat with `STUB_HF_FAIL=1`: asserts exit 1 and `vllm` is NOT invoked.
8. Add **Test 16b (Darwin non-`arm64` rejection):**
   - `VLLM_UNAME_S=Darwin VLLM_UNAME_M=x86_64 "${RUN_MODEL}" multi --vllm --dry-run` → exit 1, output contains `Apple Silicon` and `x86_64`.
9. Verify `lib/run-model-llama-dot-cpp.sh`, `lib/run-model-vllm.sh`, `lib/run-model-whisper.sh` exist in `tests/test_vllm.sh`.

- [ ] **Step 2: Run `tests/test_vllm.sh` to verify new Section 2 tests fail**

Run: `bash tests/test_vllm.sh`
Expected: FAIL on Tests 10b, 11b, 12c, 14b, 15f, 15g, 16b.

- [ ] **Step 3: Create `lib/run-model-whisper.sh`**

Extract the `transcription` block from `bin/run-model` into `lib/run-model-whisper.sh` inside `run_whisper_backend() { ... }` (using `#!/usr/bin/env bash` header comment/shebang; no behavior change).

- [ ] **Step 4: Create `lib/run-model-llama-dot-cpp.sh`**

Extract the `LLAMA_SERVER`/`LLAMA_CLI` defaults plus the `text` and `multi` (llama.cpp GGUF) blocks from `bin/run-model` into `lib/run-model-llama-dot-cpp.sh` inside `run_llama_dot_cpp_backend() { ... }` (no behavior change).

- [ ] **Step 5: Create `lib/run-model-vllm.sh`**

Implement `VLLM_VENV_DIR`, `find_vllm`, `find_hf`, and `run_vllm_backend()` in `lib/run-model-vllm.sh`:
1. Detect `vllm_os="${VLLM_UNAME_S:-"$(uname -s 2>/dev/null || echo "unknown")"}"` and `vllm_arch="${VLLM_UNAME_M:-"$(uname -m 2>/dev/null || echo "unknown")"}"`.
2. If `vllm_os == "Darwin"` and `vllm_arch != "arm64"`, write `"Error: --vllm on macOS requires Apple Silicon (arm64; detected ${vllm_arch})."` to stderr and exit 1.
3. Preserve dual-stack `HOST` normalization (`0.0.0.0,::` / `::,0.0.0.0` → `::`) and fail-fast `VLLM_BIN` check before downloads (skipped for `--dry-run` / `--download-only`).
4. Select default model (`mlx-community/Qwen4-35B-A3B-oQ4e-mtp` on Darwin, `primitive-ai/Qwen4-35B-A3B-NVFP4A16` otherwise) and track `using_default_model`.
5. Resolve `chat_template_path` and `need_template_download` on Darwin per Spec Section 5.4 and Review Focus #1 & #4:
   - Explicit `VLLM_CHAT_TEMPLATE` (tilde-expanded) takes precedence (`need_template_download="false"`).
   - Default model uses `${local_model_dir}/tokenizer-compat/chat_template.jinja` (`need_template_download="true"`).
   - Custom model uses `${local_model_dir}/chat_template.jinja` or `${local_model_dir}/tokenizer-compat/chat_template.jinja` only if the file already exists (`need_template_download="false"`).
6. Handle HF downloads + `.download-complete` sentinel:
   - Only check/require `HF_BIN` if `need_model_download` or `need_template_fetch` is true.
   - Download model repo if `need_model_download`; download `Qwen/Qwen4-35B-A3B` `tokenizer-compat/chat_template.jinja` into `${local_model_dir}` if `need_template_fetch`; only write `${sentinel}` after both succeed.
   - Handle `--download-only` (including `--dry-run` printing both `hf download` commands when `need_template_download == "true"`).
7. Build `cmd_args` with shared flags (`serve`, `--served-model-name jzaleski/multi`, `--host`, `--port`, `--trust-remote-code`, `--tensor-parallel-size 1`, `--max-model-len`, `--gpu-memory-utilization`, `--enable-auto-tool-choice`, `--tool-call-parser`, `--reasoning-parser`):
   - On `Darwin`: defaults `qwen3_coder`/`qwen3`, adds `--chat-template "${chat_template_path}"` when non-empty, omits all CUDA/Spark-only flags; sets `VLLM_ENGINE_READY_TIMEOUT_S="${VLLM_ENGINE_READY_TIMEOUT_S:-1800}"` and forwards `VLLM_USE_RUST_FRONTEND` only when non-empty.
   - On `Linux` / other: keeps exact existing Spark `cmd_args` (defaults `qwen4`/`qwen4`, `--enable-prefix-caching`, `--disable-flashinfer-autotune`, `--kv-cache-dtype nvfp4`, `--attention-config.indexer_kv_dtype fp8`, INT4 `lm_head` `--quantization-config`, MTP-4 `--speculative-config`) and exports `VLLM_USE_RUST_FRONTEND="${VLLM_USE_RUST_FRONTEND:-1}"` and `VLLM_ENGINE_READY_TIMEOUT_S="${VLLM_ENGINE_READY_TIMEOUT_S:-1800}"`.
8. Preserve exact quoting of `"${cmd_args[@]}" "${extra_args[@]}"` on both `--dry-run` and `exec`.

- [ ] **Step 6: Refactor `bin/run-model` to orchestrate `lib/run-model-*.sh`**

Slim `bin/run-model` to:
- `repo_root`, `MODELS_DIR`, shared helpers (`find_binary`, `find_python`, `require_model`, `require_split_model`)
- Updated `print_help()` (note `--vllm` supports Linux/CUDA NVFP4A16 and macOS/Apple Silicon MLX-VLM Q4)
- CLI argument parsing and cross-cutting validation
- Backend dispatch:
  - `transcription` → `source "${repo_root}/lib/run-model-whisper.sh"; run_whisper_backend;`
  - `multi` + `use_vllm == "true"` → `source "${repo_root}/lib/run-model-vllm.sh"; run_vllm_backend;`
  - `text` or `multi` → `source "${repo_root}/lib/run-model-llama-dot-cpp.sh"; run_llama_dot_cpp_backend;`

- [ ] **Step 7: Run all test suites to verify everything passes**

Run:
```bash
bash tests/test_run_model.sh
bash tests/test_vllm.sh
bash tests/test_opencode_wrapper.sh
python3 -m unittest discover -s tests
```
Expected: All suites exit 0 with 0 failures.

- [ ] **Step 8: Commit**

```bash
git add bin/run-model lib/run-model-llama-dot-cpp.sh lib/run-model-vllm.sh lib/run-model-whisper.sh tests/test_vllm.sh
git commit -m "feat(run-model): split backends into lib/ and add macOS vllm-metal support"
```

---

### Task 3: Update Documentation (`README.md` & `AGENTS.md`)

**Files:**
- Modify: `README.md`
- Modify: `AGENTS.md`

**Interfaces:**
- Consumes: Final CLI/env/layout specification from `docs/specs/2026-12-16-vllm-macos-design.md`
- Produces: Synchronized `README.md` and `AGENTS.md`

- [ ] **Step 1: Update `README.md`**

Update all occurrences in `README.md` to reflect:
1. Default Python version `3.12.16` (replacing `3.14.3` in project tree, `.default-python-version`, and `bin/configure-python` table).
2. `lib/` entries in the Project Structure tree (`run-model-llama-dot-cpp.sh`, `run-model-vllm.sh`, `run-model-whisper.sh`, `whisper_server.py`).
3. `bin/configure-vllm` description: Linux/CUDA wheel install AND macOS Apple Silicon (`arm64`) source build of `vllm-project/vllm-metal` (at `~/src/vllm-project/vllm-metal`, gated by `EXTENDED_BOOTSTRAP=true`, recreating venv on Python minor mismatch).
4. `bin/run-model multi --vllm` overview, CLI flag docs, model table, examples, and architecture section:
   - Linux/CUDA (DGX Spark GB10): `primitive-ai/Qwen4-35B-A3B-NVFP4A16` (existing details preserved).
   - macOS/Apple Silicon (`vllm-metal`): `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint), auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja`), `qwen3_coder` / `qwen3` parsers (overridable via `VLLM_TOOL_CALL_PARSER` / `VLLM_REASONING_PARSER`), text-only without MTP/prefix caching until upstream `vllm-metal#1485` lands them.
   - Model cache layout note (`${MODELS_DIR}/<namespace>/<model-name>`).

- [ ] **Step 2: Update `AGENTS.md`**

Update the matching sections in `AGENTS.md` (Project Overview, Project Structure, Build/Test Commands, Environment Variables, Architecture, Bootstrap System table) to stay 100% consistent with `README.md` and `docs/specs/2026-12-16-vllm-macos-design.md`.

- [ ] **Step 3: Verify no stale `3.14.3` or "Linux-only" vLLM claims remain**

Run:
```bash
grep -n "3\.14\.3\|Linux-only" README.md AGENTS.md || true
```
Expected: No matches.

- [ ] **Step 4: Commit**

```bash
git add README.md AGENTS.md
git commit -m "docs: document macOS vllm-metal support, modular run-model backends, and Python 3.12.16"
```

---

## Parallel Dispatch Analysis

### Batch 1 (independent — dispatch together):
- **Task 1** (`.default-python-version`, `bin/configure-vllm`, `tests/test_vllm.sh` Section 1)
- **Task 3** (`README.md`, `AGENTS.md` — Doc-Worker)
  Rationale: Zero overlapping files and no runtime dependency between them; Task 3 derives directly from the approved spec.

### Batch 2 (depends on Batch 1):
- **Task 2** (`bin/run-model`, `lib/run-model-llama-dot-cpp.sh`, `lib/run-model-vllm.sh`, `lib/run-model-whisper.sh`, `tests/test_vllm.sh` Section 2)
  Rationale: Modifies `tests/test_vllm.sh` (shared with Task 1) and runs the full regression suite across all scripts once Task 1 is committed.
