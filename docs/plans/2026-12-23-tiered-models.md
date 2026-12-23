# Tiered Local Model Infrastructure (`high`, `medium`, `low`) Implementation Plan

> **For agentic workers:** Use skills/coder to implement each task. Read the full task description — don't summarize or skip steps.

**Goal:** Replace the `multi` / `local-multi` model tier with three capability tiers (`high`, `medium`, `low`) backed by modular pure-Bash profiles in `lib/models/*.sh`, updated OpenCode V2 providers, `llama.cpp` `--download-only` support, and a stdlib-only `bin/test-model` live validator.

**Architecture:** `bin/run-model` parses CLI arguments without leaking model-specific defaults, sources `lib/models/<purpose>.sh` for metadata/resolution/defaults, and delegates execution to `lib/run-model-{llama-dot-cpp,vllm,whisper}.sh`. OpenCode V2 config (`opencode.json`) replaces `local-multi` with `local-high`, `local-medium`, and `local-low` templated with `http://server-hostname-or-ip:server-port/v1`, and `bin/test-model` provides live HTTP capability validation.

**Tech Stack:** Bash (`#!/usr/bin/env bash`, `set -e;`), Python 3 stdlib (`bin/test-model`, `unittest`), OpenCode V2 JSON config.

**Spec:** `docs/specs/2026-12-23-tiered-models-design.md`

## Global Constraints

- **No backwards compatibility:** Remove `multi`, `--multi`, `jzaleski/multi`, and `local-multi` completely across CLI, scripts, `opencode.json`, tests, and docs.
- **Bash style:** All `.sh` / `bin/` Bash scripts use `#!/usr/bin/env bash`, `set -e;`, quoted expansions `"${VAR:-default}"`, and `repo_root` relative path resolution. No `jq` dependency in `bin/run-model`.
- **Universal defaults:** All LLM tiers (`high`, `medium` GGUF, `low`, `text`) default to `-q 4` (`UD-Q4_K_XL`), `65536` context (`CTX_SIZE`), and port `8080` (`8765` for `transcription`).
- **Python minimal footprint:** `bin/test-model` and `tests/test_model_smoke.py` use Python 3 stdlib only (no new packages in `requirements.txt`).
- **OpenCode V2 contract:** `home/.config/opencode/opencode.json` must pass `tests/test_opencode_agents_skills.py`; model definitions omit `"name"` so `model-curator` appends `[Local]`; `baseURL` uses `"http://server-hostname-or-ip:server-port/v1"`.

## Review Focus

1. **Reasoning flag isolation across tiers:** `low` (Gemma 4) defaults to `--reasoning off` + `--chat-template-kwargs '{"enable_thinking":false}'` and switches to `'{"enable_thinking":true}'` under `--reasoning on`, while `high`/`medium` use `reasoning_effort` and `--no-reasoning` does not override explicit `--chat-template-kwargs`.
2. **Custom local `-m` with `--download-only` on `llama.cpp`:** Passing a local `-m /path/to/model.gguf` alongside `--download-only` must exit 1 with a clear error rather than attempting default HF downloads or exiting 0 silently.
3. **Checkpoint-specific vLLM flags on Linux:** Passing a custom `-m <other-repo>` to `medium --vllm` on Linux must NOT emit `primitive-ai/Qwen4-35B-A3B-NVFP4A16`'s `--quantization-config '{"targets":{"*lm_head":...}}'` override.
4. **`high` (`GLM-5.3-Flash`) per-quant shard & path mapping:** `-q 8` must resolve `Q8_0/GLM-5.3-Flash-Q8_0-00001-of-00008.gguf` (`num_parts=8`), while `-q 4` resolves `UD-Q4_K_XL/GLM-5.3-Flash-UD-Q4_K_XL-00001-of-00006.gguf` (`num_parts=6`).
5. **`bin/test-model --text-only` and `--all` per-tier URL overrides:** `--text-only` must skip single/multi-image checks cleanly (`SKIP`, exit 0), and `--all` must honor `--high-url`, `--medium-url`, `--low-url`, `--text-url`, and `--transcription-url`.

---

### Task 1: Model Profile Infrastructure (`bin/run-model`, Backend Runners, `text`/`medium`/`transcription`)

**Files:**
- Create: `lib/models/text.sh`
- Create: `lib/models/medium.sh`
- Create: `lib/models/transcription.sh`
- Modify: `bin/run-model`
- Modify: `lib/run-model-llama-dot-cpp.sh`
- Modify: `lib/run-model-vllm.sh`
- Modify: `lib/run-model-whisper.sh`
- Test: `tests/test_run_model.sh`
- Test: `tests/test_vllm.sh`

**Interfaces:**
- Produces (Profile contract sourced by `bin/run-model` and `lib/run-model-*.sh`):
  - Variables: `PROFILE_NAME`, `PROFILE_ALIAS`, `PROFILE_BACKENDS`, `PROFILE_DEFAULT_PORT`, `PROFILE_DEFAULT_CTX_SIZE`, `PROFILE_CAPABILITIES`
  - `profile_resolve_gguf "<quantization>"`: sets `hf_repo`, `hf_base`, `base_model`, `model`, `num_parts`, `mmproj_hf_filename`, `mtp_hf_filename`
  - `profile_apply_llama_defaults`: populates unset `port`, `temp`, `top_k`, `top_p`, `min_p`, `presence_penalty`, `repeat_penalty`, `batch_size`, `ubatch_size`, `cache_type_k`, `cache_type_v`, `cache_ram`, `lazy_mode`, `fit_mode`, `reasoning`, `reasoning_effort`, `chat_template_kwargs`, `speculative`, `spec_type`, `draft_max`, `mmproj_required`
  - `profile_resolve_vllm "<vllm_os>"` (in `medium.sh`): sets `default_vllm_model`, `chat_template_repo`, `chat_template_file`, `default_gpu_memory_utilization`, `default_tool_call_parser`, `default_reasoning_parser`, `default_use_rust_frontend`
  - `profile_append_vllm_flags "<vllm_os>" "<vllm_model>"` (in `medium.sh`): appends checkpoint- and OS-appropriate flags to `cmd_args`

- [ ] **Step 1: Update `tests/test_run_model.sh` and `tests/test_vllm.sh` to expect `medium` (replacing `multi`), `--download-only` for `llama.cpp`, and `Qwen/Qwen4-35B-A3B-FP8` Linux vLLM defaults**

In `tests/test_run_model.sh`:
- Replace `multi` / `--multi` / `jzaleski/multi` tests (Tests 5, 6, 6b, 6c, 6d, 7, 17, 18, 25) with `medium` / `--medium` / `jzaleski/medium` (`Qwen4-35B-A3B`).
- Add Test 19b asserting `bin/run-model multi --dry-run` and `bin/run-model --multi --dry-run` exit with code `1` (removed).
- Add Tests 28a–28d for `llama.cpp` `--download-only`:
  - `bin/run-model medium --download-only --dry-run` exits 0 and prints `bin/download-model` commands for part 1 (`00001-of-00002`), part 2 (`00002-of-00002`), and `mmproj-BF16.gguf`.
  - `bin/run-model text -m /tmp/custom.gguf --download-only` exits 1 with an error mentioning `--download-only`.
  - Stubbed `bin/download-model` / `MODELS_DIR` verification or `--dry-run` assertions showing `N_GPU_LAYERS` defaults to `-1` and `text` omits `--lazy-mode` while keeping `--cache-ram 8192` and `--fit off`.

In `tests/test_vllm.sh`:
- Replace `multi --vllm` with `medium --vllm` and `jzaleski/multi` with `jzaleski/medium`.
- Update Test 10 (Linux default) assertions:
  - Expect `${default_models_dir}/Qwen/Qwen4-35B-A3B-FP8`
  - Expect `--gpu-memory-utilization 0.75`
  - Expect `--served-model-name jzaleski/medium`
  - Assert `assert_not_contains "${output}" "--quantization-config"` (FP8 baseline omits `NVFP4A16` `*lm_head` override).
- Add Test 10c verifying `-m primitive-ai/Qwen4-35B-A3B-NVFP4A16` on Linux *does* emit `--quantization-config '{"targets":{"*lm_head":{"weight":"int4_per_group_32_asym"}}}'`, and Test 10d verifying custom `-m custom-org/Qwen4-custom` on Linux does *not* emit `--quantization-config` or `--kv-cache-dtype nvfp4`.
- Update Test 16: reject `text --vllm` and `transcription --vllm` mentioning `medium`; remove the old assertion rejecting `--download-only` without `--vllm` (replace with asserting `bin/run-model medium --download-only --dry-run` exits 0!).

- [ ] **Step 2: Run both test suites to verify the new tests fail against the old code**

Run: `bash tests/test_run_model.sh && bash tests/test_vllm.sh`
Expected: FAIL on `medium`, `Qwen/Qwen4-35B-A3B-FP8`, `0.75`, and `llama.cpp` `--download-only`.

- [ ] **Step 3: Create `lib/models/text.sh`, `lib/models/medium.sh`, and `lib/models/transcription.sh`**

- `lib/models/text.sh`:
  - `PROFILE_NAME="text"`, `PROFILE_ALIAS="jzaleski/text"`, `PROFILE_BACKENDS="llama.cpp"`, `PROFILE_DEFAULT_PORT="8080"`, `PROFILE_DEFAULT_CTX_SIZE="65536"`, `PROFILE_CAPABILITIES="text,tools"`
  - `profile_resolve_gguf`: `unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF`, `num_parts=1`, `mmproj_hf_filename=""`, `mtp_hf_filename=""`, preserves `${MODELS_DIR}/${hf_repo}/UD-Q${quant}_K_XL/...` and legacy `${MODELS_DIR}/unsloth/...` fallback.
  - `profile_apply_llama_defaults`: `temp=0.15`, `top_k=-1`, `top_p=1.00`, `min_p=0.0`, `repeat_penalty=1.0`, `batch_size=2048`, `ubatch_size=1024`, `cache_type_k=q8_0`, `cache_type_v=q8_0`, `cache_ram=8192`, `fit_mode=off`, `draft_max=5`, `mmproj_required=false`.
- `lib/models/medium.sh`:
  - `PROFILE_NAME="medium"`, `PROFILE_ALIAS="jzaleski/medium"`, `PROFILE_BACKENDS="llama.cpp vllm"`, `PROFILE_DEFAULT_PORT="8080"`, `PROFILE_DEFAULT_CTX_SIZE="65536"`, `PROFILE_CAPABILITIES="text,image,tools,reasoning"`
  - `profile_resolve_gguf`: `unsloth/Qwen4-35B-A3B-GGUF`, `num_parts=2` for `2|3|4|5|6|8`, `mmproj_hf_filename="mmproj-BF16.gguf"`, `mtp_hf_filename="MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf"`.
  - `profile_apply_llama_defaults`: `temp=1.0`, `top_k=20`, `top_p=0.95`, `min_p=0.0`, `presence_penalty=0.0`, `repeat_penalty=1.0`, `batch_size=2048`, `ubatch_size=512`, `cache_type_k=f16`, `cache_type_v=f16`, `lazy_mode=off`, `reasoning=${reasoning:-on}`, `reasoning_effort=${reasoning_effort:-high}`, `speculative=${speculative:-true}`, `spec_type=${spec_type:-draft-mtp}`, `draft_max=${draft_max:-2}`, `mmproj_required=true`. If `chat_template_kwargs` was not explicitly set and `reasoning != "off"`, set `chat_template_kwargs="{\"reasoning_effort\":\"${reasoning_effort}\"}"`.
  - `profile_resolve_vllm` + `profile_append_vllm_flags`: Linux default `Qwen/Qwen4-35B-A3B-FP8` with `default_gpu_memory_utilization="0.75"`, `qwen4`/`qwen4`, `VLLM_USE_RUST_FRONTEND=1`, `--enable-prefix-caching`, `--disable-flashinfer-autotune`, `--kv-cache-dtype nvfp4`, `--attention-config.indexer_kv_dtype fp8`, MTP-3 (`--speculative-config` unless `speculative == "false"`); appends `--quantization-config '{"targets":{"*lm_head":{"weight":"int4_per_group_32_asym"}}}'` ONLY when `vllm_model` ends with `primitive-ai/Qwen4-35B-A3B-NVFP4A16`; for custom Linux `-m` repos, omits NVFP4/FP8/MTP-specific flags unless explicitly passed via `--`. Darwin default `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` with `0.60`, `Qwen/Qwen4-35B-A3B` `tokenizer-compat/chat_template.jinja`, `qwen3_coder`/`qwen3`.
- `lib/models/transcription.sh`:
  - `PROFILE_NAME="transcription"`, `PROFILE_ALIAS="jzaleski/transcription"`, `PROFILE_BACKENDS="whisper"`, `PROFILE_DEFAULT_PORT="8765"`, `PROFILE_DEFAULT_CTX_SIZE=""`, `PROFILE_CAPABILITIES="audio"`

- [ ] **Step 4: Refactor `bin/run-model` and `lib/run-model-{llama-dot-cpp,vllm,whisper}.sh`**

- In `bin/run-model`:
  - Update `print_help` and CLI parsing: accept `high|medium|low|text|transcription` and `--high`, `--medium`, `--low`, `--text`, `--transcription` (remove `multi`/`--multi`).
  - Leave model-specific variables empty until profile loads (`port="${PORT:-""}"`, `reasoning=""`, `reasoning_effort=""`, `speculative=""`, `spec_type=""`, `draft_max=""`, `gpu_memory_utilization="${GPU_MEMORY_UTILIZATION:-""}"`, `n_gpu_layers="${N_GPU_LAYERS:-"-1"}"`). Track `chat_template_kwargs_cli` / `reasoning_cli`.
  - Remove the `--download-only requires --vllm` check.
  - Source `"${repo_root}/lib/models/${purpose}.sh"`, validate requested backend (`--vllm` / `--cli`) against `PROFILE_BACKENDS`, then dispatch to `run_whisper_backend`, `run_vllm_backend`, or `run_llama_dot_cpp_backend`.
- In `lib/run-model-llama-dot-cpp.sh`:
  - Call `profile_apply_llama_defaults` and (if `model` is unset) `profile_resolve_gguf "${quantization}"`.
  - Implement `--download-only` (including `--download-only --dry-run` printing `bin/download-model` commands for every part `1..num_parts` + `mmproj` if `mmproj_required == "true"` + `draft_model` if requested, and rejecting custom local `-m` with exit 1).
  - Conditionally append `--mmproj`, `--cache-ram`, `--lazy-mode`, `--fit`, `--presence-penalty`, `--reasoning`, `--reasoning-effort`, `--chat-template-kwargs`, and speculative flags only when non-empty/enabled by the profile.
- In `lib/run-model-vllm.sh`:
  - Call `profile_resolve_vllm "${vllm_os}"` and `profile_append_vllm_flags "${vllm_os}" "${vllm_model}"` instead of hardcoding Qwen4 paths/flags.
- In `lib/run-model-whisper.sh`:
  - Read `port="${port:-${PROFILE_DEFAULT_PORT}}"`.

- [ ] **Step 5: Run tests to verify Task 1 passes**

Run: `bash tests/test_run_model.sh && bash tests/test_vllm.sh`
Expected: PASS (0 failures).

- [ ] **Step 6: Commit Task 1**

```bash
git add bin/run-model lib/models/text.sh lib/models/medium.sh lib/models/transcription.sh \
  lib/run-model-llama-dot-cpp.sh lib/run-model-vllm.sh lib/run-model-whisper.sh \
  tests/test_run_model.sh tests/test_vllm.sh
git commit -m "refactor(run-model): extract model profiles, migrate multi to medium, add llama.cpp --download-only"
```

---

### Task 2: `low` Tier Profile (`Gemma 4 26B-A4B`)

**Files:**
- Create: `lib/models/low.sh`
- Modify: `tests/test_run_model.sh`

**Interfaces:**
- Consumes: Profile contract from Task 1 (`bin/run-model`, `lib/run-model-llama-dot-cpp.sh`).
- Produces: `lib/models/low.sh` defining `PROFILE_NAME="low"`, `PROFILE_ALIAS="jzaleski/low"`, `profile_resolve_gguf`, `profile_apply_llama_defaults`.

- [ ] **Step 1: Write failing tests for `low` in `tests/test_run_model.sh`**

Add tests covering:
- `bin/run-model low --dry-run`: verifies `llama-server`, `unsloth/gemma-4-26B-A4B-it-GGUF/gemma-4-26B-A4B-it-UD-Q4_K_XL.gguf`, `gemma-4-26B-A4B-it-UD-Q4_K_XL.mmproj`, `--alias jzaleski/low`, `--port 8080`, `--ctx-size 65536`, `--cache-type-k q8_0`, `--cache-type-v q8_0`, `--temp 1.0`, `--top-p 0.95`, `--top-k 64`, `--reasoning off`, `--chat-template-kwargs {"enable_thinking":false}`, and `assert_not_contains` for `--spec-type`.
- `bin/run-model low -q 6 -c 32768 --reasoning on --dry-run`: verifies `UD-Q6_K_XL.gguf`, `--ctx-size 32768`, `--reasoning on`, and `--chat-template-kwargs {"enable_thinking":true}` (Review Focus #1).
- `bin/run-model --low -q 5 --dry-run` and `bin/run-model low --download-only --dry-run`: verifies single-file `gemma-4-26B-A4B-it-UD-Q5_K_XL.gguf` + `mmproj-BF16.gguf` download commands.
- `bin/run-model low --vllm --dry-run`: exits with code 1.

- [ ] **Step 2: Run `tests/test_run_model.sh` to verify failure**

Run: `bash tests/test_run_model.sh`
Expected: FAIL (`unknown purpose 'low'`).

- [ ] **Step 3: Implement `lib/models/low.sh`**

- `PROFILE_NAME="low"`, `PROFILE_ALIAS="jzaleski/low"`, `PROFILE_BACKENDS="llama.cpp"`, `PROFILE_DEFAULT_PORT="8080"`, `PROFILE_DEFAULT_CTX_SIZE="65536"`, `PROFILE_CAPABILITIES="text,image,tools,reasoning"`
- `profile_resolve_gguf`: maps `2|3|4|5|6|8` → `${MODELS_DIR}/unsloth/gemma-4-26B-A4B-it-GGUF/gemma-4-26B-A4B-it-UD-Q${quant}_K_XL.gguf` (`num_parts=1`), `mmproj_hf_filename="mmproj-BF16.gguf"`, `mtp_hf_filename="MTP/mtp-gemma-4-26B-A4B-it-Q8_0.gguf"`.
- `profile_apply_llama_defaults`: `temp=1.0`, `top_p=0.95`, `top_k=64`, `min_p=0.0`, `repeat_penalty=1.0`, `batch_size=2048`, `ubatch_size=512`, `cache_type_k=q8_0`, `cache_type_v=q8_0`, `fit_mode=off`, `reasoning=${reasoning:-off}`, `speculative=${speculative:-false}`, `spec_type=${spec_type:-draft-mtp}`, `draft_max=${draft_max:-2}`, `mmproj_required=true`. If `chat_template_kwargs` was not explicitly provided: set `'{"enable_thinking":true}'` when `reasoning == "on"`, else `'{"enable_thinking":false}'`.

- [ ] **Step 4: Run `tests/test_run_model.sh` to verify pass**

Run: `bash tests/test_run_model.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit Task 2**

```bash
git add lib/models/low.sh tests/test_run_model.sh
git commit -m "feat(models): add low tier profile (Gemma 4 26B-A4B)"
```

---

### Task 3: `high` Tier Profile (`GLM-5.3-Flash 320B-A18B`)

**Files:**
- Create: `lib/models/high.sh`
- Modify: `tests/test_run_model.sh`

**Interfaces:**
- Consumes: Profile contract from Task 1 (`bin/run-model`, `lib/run-model-llama-dot-cpp.sh`).
- Produces: `lib/models/high.sh` defining `PROFILE_NAME="high"`, `PROFILE_ALIAS="jzaleski/high"`, `profile_resolve_gguf`, `profile_apply_llama_defaults`.

- [ ] **Step 1: Write failing tests for `high` in `tests/test_run_model.sh`**

Add tests covering:
- `bin/run-model high --dry-run`: verifies `llama-server`, `unsloth/GLM-5.3-Flash-GGUF/UD-Q4_K_XL/GLM-5.3-Flash-UD-Q4_K_XL-00001-of-00006.gguf`, `GLM-5.3-Flash-UD-Q4_K_XL.mmproj`, `--alias jzaleski/high`, `--port 8080`, `--ctx-size 65536`, `--cache-type-k f16`, `--cache-type-v f16`, `--temp 1.0`, `--top-p 0.95`, `--reasoning on`, `--reasoning-effort high`, `--chat-template-kwargs {"reasoning_effort":"high"}`, and `assert_not_contains` for `--spec-type`.
- Quantization shard mapping tests (Review Focus #4):
  - `-q 2 --dry-run` → `UD-Q2_K_XL/GLM-5.3-Flash-UD-Q2_K_XL-00001-of-00004.gguf`
  - `-q 3 --dry-run` → `UD-Q3_K_XL/GLM-5.3-Flash-UD-Q3_K_XL-00001-of-00004.gguf`
  - `-q 5 --dry-run` → `UD-Q5_K_XL/GLM-5.3-Flash-UD-Q5_K_XL-00001-of-00006.gguf`
  - `-q 6 --dry-run` → `UD-Q6_K_XL/GLM-5.3-Flash-UD-Q6_K_XL-00001-of-00007.gguf`
  - `-q 8 --dry-run` → `Q8_0/GLM-5.3-Flash-Q8_0-00001-of-00008.gguf` and `GLM-5.3-Flash-Q8_0.mmproj`
- `bin/run-model high --download-only --dry-run`: prints all 6 part downloads (`00001-of-00006` .. `00006-of-00006`) + `mmproj-BF16.gguf`.
- `bin/run-model --high --speculative --no-reasoning --dry-run`: enables `--spec-type draft-mtp --spec-draft-n-max 2`, sets `--reasoning off`, and omits `reasoning_effort` kwargs (Review Focus #1).
- `bin/run-model high --vllm --dry-run`: exits with code 1.

- [ ] **Step 2: Run `tests/test_run_model.sh` to verify failure**

Run: `bash tests/test_run_model.sh`
Expected: FAIL (`unknown purpose 'high'`).

- [ ] **Step 3: Implement `lib/models/high.sh`**

- `PROFILE_NAME="high"`, `PROFILE_ALIAS="jzaleski/high"`, `PROFILE_BACKENDS="llama.cpp"`, `PROFILE_DEFAULT_PORT="8080"`, `PROFILE_DEFAULT_CTX_SIZE="65536"`, `PROFILE_CAPABILITIES="text,image,tools,reasoning"`
- `profile_resolve_gguf`: maps `2` (4 parts, `UD-Q2_K_XL`), `3` (4 parts, `UD-Q3_K_XL`), `4` (6 parts, `UD-Q4_K_XL`), `5` (6 parts, `UD-Q5_K_XL`), `6` (7 parts, `UD-Q6_K_XL`), `8` (8 parts, `Q8_0/GLM-5.3-Flash-Q8_0.gguf`), `mmproj_hf_filename="mmproj-BF16.gguf"`, `mtp_hf_filename=""`.
- `profile_apply_llama_defaults`: `temp=1.0`, `top_p=0.95`, `top_k=-1`, `min_p=0.0`, `repeat_penalty=1.0`, `batch_size=2048`, `ubatch_size=512`, `cache_type_k=f16`, `cache_type_v=f16`, `lazy_mode=off`, `fit_mode=off`, `reasoning=${reasoning:-on}`, `reasoning_effort=${reasoning_effort:-high}`, `speculative=${speculative:-false}`, `spec_type=${spec_type:-draft-mtp}`, `draft_max=${draft_max:-2}`, `mmproj_required=true`. If `chat_template_kwargs` was not explicitly provided and `reasoning != "off"`, set `chat_template_kwargs="{\"reasoning_effort\":\"${reasoning_effort}\"}"`.

- [ ] **Step 4: Run `tests/test_run_model.sh` to verify pass**

Run: `bash tests/test_run_model.sh`
Expected: PASS (0 failures).

- [ ] **Step 5: Commit Task 3**

```bash
git add lib/models/high.sh tests/test_run_model.sh
git commit -m "feat(models): add high tier profile (GLM-5.3-Flash 320B-A18B)"
```

---

### Task 4: OpenCode Tier Providers (`opencode.json`) & Contract Tests

**Files:**
- Modify: `home/.config/opencode/opencode.json`
- Modify: `tests/test_opencode_agents_skills.py`

**Interfaces:**
- Produces: OpenCode V2 `providers` (`local-high`, `local-medium`, `local-low`, `local-text`) and `model-curator` `labels` in `home/.config/opencode/opencode.json`.

- [ ] **Step 1: Update `tests/test_opencode_agents_skills.py` with failing assertions for the 4 local tier providers**

- Update `REQUIRED_LOCAL_PROVIDERS` to `("local-high", "local-medium", "local-low", "local-text")`.
- Assert `"local-multi"` is NOT present in `providers` or `model-curator` `labels`.
- Assert in `TestOpencodeRepositoryContracts`:
  - Each of `local-high`, `local-medium`, `local-low`, `local-text` has `"baseURL": "http://server-hostname-or-ip:server-port/v1"`, matching `jzaleski/<tier>` model key, omitted `"name"` on the model object (so `model-curator` `[Local]` works), `context: 65536`, `input: 57344`, `output: 8192`, `tools: True`, `["text", "image"]` input for `high`/`medium`/`low` and `["text"]` for `text`, and `"Local"` label in `plugins[0]["options"]["labels"]`.
- Update `_make_valid_opencode_config()` test helper in `tests/test_opencode_agents_skills.py` to match the new `REQUIRED_LOCAL_PROVIDERS`.

- [ ] **Step 2: Run `python3 -m unittest tests/test_opencode_agents_skills.py` to verify failure**

Run: `python3 -m unittest tests/test_opencode_agents_skills.py`
Expected: FAIL (`Missing required local provider: 'local-high'`).

- [ ] **Step 3: Update `home/.config/opencode/opencode.json`**

- Replace `local-multi` with `local-high`, `local-medium`, and `local-low` (each with `"baseURL": "http://server-hostname-or-ip:server-port/v1"`, `"limit": {"context": 65536, "input": 57344, "output": 8192}`, `"capabilities": {"input": ["text", "image"], "output": ["text"], "tools": true}`, and no `"name"` inside `models["jzaleski/<tier>"]`).
- Update `local-text` `"baseURL"` to `"http://server-hostname-or-ip:server-port/v1"`.
- Update `plugins[0].options.labels` to `"local-high": "Local"`, `"local-medium": "Local"`, `"local-low": "Local"`, `"local-text": "Local"` (removing `"local-multi"`).

- [ ] **Step 4: Run `python3 -m unittest discover -s tests` to verify pass**

Run: `python3 -m unittest discover -s tests`
Expected: PASS (OK).

- [ ] **Step 5: Commit Task 4**

```bash
git add home/.config/opencode/opencode.json tests/test_opencode_agents_skills.py
git commit -m "feat(opencode): replace local-multi with local-high, local-medium, and local-low"
```

---

### Task 5: Live Endpoint Smoke & Capability Validator (`bin/test-model`)

**Files:**
- Create: `bin/test-model`
- Create: `tests/test_model_smoke.py`

**Interfaces:**
- Produces: Executable `bin/test-model` (`--url`, `--high-url`, `--medium-url`, `--low-url`, `--text-url`, `--transcription-url`, `--model`, `--text-only`, `--all`, `--concurrency`, `--context-tokens`, `--timeout`, `--json`) testable via `tests/test_model_smoke.py`.

- [ ] **Step 1: Write `tests/test_model_smoke.py` with a stdlib mock OpenAI/Whisper HTTP server**

Write `unittest.TestCase` tests exercising `bin/test-model` via `subprocess` (or imported module + CLI):
- `test_llm_full_multimodal_suite_passes`: mock `/v1/models` + `/v1/chat/completions` (handling normal JSON, SSE `text/event-stream` with `[DONE]`, single/multi-image `image_url` checks, `response_format` JSON, `tool_calls` -> `role: tool` continuation, multi-turn history, context prompt, and concurrent requests) → `bin/test-model medium --url http://127.0.0.1:<port>/v1 --json` exits 0 and reports all 10 checks `PASS`.
- `test_llm_text_only_skips_vision_checks` (Review Focus #5): `bin/test-model medium --url ... --text-only --json` and `bin/test-model text --url ... --json` skip single-image and multi-image (`SKIP`) and exit 0 without sending `image_url` payloads.
- `test_transcription_suite_passes`: mock `GET /health`, `GET /v1/models`, `POST /v1/audio/transcriptions` → `bin/test-model transcription --url http://127.0.0.1:<port> --json` exits 0.
- `test_all_honors_per_tier_urls` (Review Focus #5): spin up mock servers on distinct ports and run `bin/test-model --all --high-url ... --medium-url ... --low-url ... --text-url ... --transcription-url ... --json` → exits 0 and hits each target URL with the expected `jzaleski/<tier>` model ID.
- `test_missing_model_in_v1_models_fails`: mock `/v1/models` returning wrong ID → exits non-zero with clear error.

- [ ] **Step 2: Run `python3 -m unittest tests/test_model_smoke.py` to verify failure**

Run: `python3 -m unittest tests/test_model_smoke.py`
Expected: FAIL (`No such file or directory: bin/test-model`).

- [ ] **Step 3: Implement `bin/test-model`**

Implement `bin/test-model` (`chmod +x`) using Python 3 stdlib only (`argparse`, `concurrent.futures`, `json`, `struct`, `urllib.request`, `wave`, `zlib`):
- Generates tiny valid PNG images in memory via `zlib`/`struct` for single- and multi-image tests, and a short valid silent WAV in memory via `wave` for transcription tests.
- Runs all 10 LLM checks (skipping vision checks on `text` or `--text-only`) and all 3 transcription checks, printing concise human-readable `PASS`/`SKIP`/`FAIL` lines (or `--json` summary) and exiting 0 only if all non-skipped checks pass.

- [ ] **Step 4: Run `python3 -m unittest tests/test_model_smoke.py` to verify pass**

Run: `python3 -m unittest tests/test_model_smoke.py`
Expected: PASS (OK).

- [ ] **Step 5: Commit Task 5**

```bash
git add bin/test-model tests/test_model_smoke.py
git commit -m "feat(test): add bin/test-model live endpoint smoke and capability validator"
```

---

### Task 6: Documentation Updates (`README.md` & `AGENTS.md`)

**Files:**
- Modify: `README.md`
- Modify: `AGENTS.md`

**Interfaces:**
- Consumes: Finalized tier names (`high`, `medium`, `low`, `text`, `transcription`), `lib/models/*.sh` layout, `Qwen/Qwen4-35B-A3B-FP8` (`GPU_MEMORY_UTILIZATION=0.75`), `opencode.json` providers/URLs, and `bin/test-model`.

- [ ] **Step 1: Update `README.md`**

- Document `high`, `medium`, `low`, `text`, `transcription`, `lib/models/*.sh`, `bin/test-model`, `--download-only` for `llama.cpp`, `Qwen/Qwen4-35B-A3B-FP8` (`0.75` default) for `medium --vllm` Linux/CUDA, `http://server-hostname-or-ip:server-port/v1` OpenCode providers (`local-high`, `local-medium`, `local-low`, `local-text`), updated project structure tree, ASCII architecture diagram, and usage examples. Remove all `multi` / `local-multi` / `jzaleski/multi` references.

- [ ] **Step 2: Update `AGENTS.md`**

- Mirror the updated model tiers, `lib/models/*.sh`, `bin/test-model`, `GPU_MEMORY_UTILIZATION` default (`0.75` Linux/CUDA, `0.60` Darwin), OpenCode provider architecture, and test commands (`tests/test_model_smoke.py`). Remove all `multi` / `local-multi` / `jzaleski/multi` references.

- [ ] **Step 3: Verify no stale `local-multi` / `jzaleski/multi` references remain and run full offline test suite**

Run:
```bash
! grep -rnE 'local-multi|jzaleski/multi|--multi' bin/ lib/ home/ tests/ README.md AGENTS.md
bash tests/test_run_model.sh
bash tests/test_vllm.sh
bash tests/test_opencode_wrapper.sh
python3 -m unittest discover -s tests
```
Expected: grep finds zero matches and all 4 test suites pass with 0 failures.

- [ ] **Step 4: Commit Task 6**

```bash
git add README.md AGENTS.md
git commit -m "docs: update README and AGENTS.md for tiered model architecture"
```

---

## Parallel Dispatch Analysis

### Batch 1 (independent — dispatch together):
- **Task 1** (`bin/run-model`, `lib/run-model-*.sh`, `lib/models/{text,medium,transcription}.sh`, `tests/test_run_model.sh`, `tests/test_vllm.sh`)
- **Task 4** (`home/.config/opencode/opencode.json`, `tests/test_opencode_agents_skills.py`)
- **Task 5** (`bin/test-model`, `tests/test_model_smoke.py`)
Rationale: Zero overlapping files across these three tasks; Task 4 and Task 5 only depend on the spec's stable interfaces.

### Batch 2 (depends on Batch 1 Task 1):
- **Task 2** (`lib/models/low.sh`, `tests/test_run_model.sh`)
Rationale: Consumes the `lib/models/*.sh` profile contract and edits `tests/test_run_model.sh` after Task 1.

### Batch 3 (depends on Batch 2 Task 2; independent from each other):
- **Task 3** (`lib/models/high.sh`, `tests/test_run_model.sh`)
- **Task 6** (`README.md`, `AGENTS.md`)
Rationale: Task 3 owns `lib/models/high.sh` + `tests/test_run_model.sh`; Task 6 owns `README.md` + `AGENTS.md` (zero file overlap).

### Post-Implementation Verification:
1. Run offline review pass (`skills/reviewer`: `spec-compliance` then `code-quality`).
2. Run live local model verification on this host for all models that fit in memory (`text`, `low`, `medium` GGUF, `medium --vllm` Darwin, `transcription`) via `bin/test-model` (leaving `high` GLM-5.3-Flash live serving to the Mac Studio M3 Ultra per user alignment).
