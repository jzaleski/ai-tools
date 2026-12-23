# Design: Tiered Local Model Infrastructure (`high`, `medium`, `low`) & Modular Model Profiles

- **Date:** 2026-12-23
- **Branch:** `feat/tiered-models`
- **Status:** Draft — awaiting user review

---

## 1. Intent & Why

This repository currently exposes a single multimodal model tier (`multi` → `jzaleski/multi` backed by Qwen4-35B-A3B), alongside `text` (Mistral-Small 3.2 24B) and `transcription` (Whisper Turbo). As local inference expands across three distinct hardware targets—while retaining the ability to co-host any tier on a Mac Studio—a single `multi` tier no longer matches the capability/latency/memory tradeoffs needed by OpenCode and local workflows.

This design evolves `multi` into a **three-tier capability abstraction** (`high`, `medium`, `low`) while extracting model-specific configuration out of `bin/run-model` and `lib/run-model-*.sh` into clean per-model Bash profiles under `lib/models/`:

| Tier / Purpose | Alias | Model | Primary Hardware Target | Runtime(s) | Default Precision |
|---|---|---|---|---|---|
| `high` | `jzaleski/high` | GLM-5.3-Flash 320B-A18B | Mac Studio (M3 Ultra) | `llama.cpp` | `UD-Q4_K_XL` (`-q 4`) |
| `medium` | `jzaleski/medium` | Qwen4-35B-A3B | DGX Spark GB10 / Mac Studio | `vLLM` / `llama.cpp` | Official `FP8` (`--vllm` Linux), `oQ4e-mtp` (`--vllm` Darwin), `UD-Q4_K_XL` (GGUF) |
| `low` | `jzaleski/low` | Gemma 4 26B-A4B | RTX 5090 (32 GB) / Mac Studio | `llama.cpp` | `UD-Q4_K_XL` (`-q 4`) |
| `text` (default) | `jzaleski/text` | Mistral Small 3.2 24B | Any (16 GB+) | `llama.cpp` | `UD-Q4_K_XL` (`-q 4`) |
| `transcription` | `jzaleski/transcription` | Whisper Turbo | Any (`cuda`/`mps`/`cpu`) | Python (`whisper_server.py`) | FP16 / FP32 (CPU) |

The core architectural principle: **OpenCode and applications select a capability tier (`local-high`, `local-medium`, `local-low`), `lib/models/*.sh` profiles define model artifacts and tuning, and deployment overrides (`HOST`, `PORT`, `-q`, `-c`) determine where and how each server runs.**

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- Replace `multi` / `jzaleski/multi` / `local-multi` with `high`, `medium`, and `low` as a **clean cutover** (no legacy `multi` aliases or deprecation shims).
- Extract model-specific definitions and flag construction into `lib/models/{high,medium,low,text,transcription}.sh` so future model upgrades only touch one profile file.
- Standardize `UD-Q4_K_XL` (`-q 4`), `65536` token context (`-c 65536`), and port `8080` (`8765` for `transcription`) as universal defaults across all LLM tiers, keeping `-q`, `-c`, `-H`, `-p`, and env vars trivially overridable per host.
- Adopt vLLM’s official DGX Spark GB10 FP8 recipe (`Qwen/Qwen4-35B-A3B-FP8`, `GPU_MEMORY_UTILIZATION=0.75`, NVFP4 KV cache, FP8 indexer, MTP-3, `qwen4` parsers, Rust frontend) as the Linux/CUDA default for `medium --vllm`, while decoupling checkpoint-specific `--quantization-config` overrides so alternative/custom `-m` models work cleanly.
- Extend `--download-only` (including `--download-only --dry-run`) to `llama.cpp` profiles, supporting per-quantization shard counts, `.mmproj`, and optional `.mtp` files.
- Update `home/.config/opencode/opencode.json` (`local-high`, `local-medium`, `local-low`, `local-text` using `http://server-hostname-or-ip:server-port/v1` placeholders), `model-curator` labels, and `tests/test_opencode_agents_skills.py`.
- Add a stdlib-only live endpoint smoke/capability validation CLI (`bin/test-model`) with an offline mock-server unit test suite.
- Update `README.md` and `AGENTS.md` to match the new tiered architecture.

### Non-Goals
- Backwards compatibility for `multi`, `--multi`, `jzaleski/multi`, or `local-multi`.
- Adding `--vllm` support for `high` (GLM-5.3-Flash), `low` (Gemma 4 26B-A4B), `text` (Mistral), or `transcription`.
- Introducing a centralized inference gateway / LiteLLM proxy (deferred to a separate future initiative).
- Per-agent model pinning inside `home/.config/opencode/agents/*.md` (agents remain model-agnostic per OpenCode V2 contract tests).

### Anti-Goals
- Leaking model-specific defaults (e.g., Qwen4's `reasoning_effort`, MTP-3, or `primitive-ai` `*lm_head` int4 quantization config) into unrelated models like GLM-5.3-Flash, Gemma 4, or custom `-m` models.
- Introducing non-stdlib Python dependencies, YAML/TOML parsers, or `jq` as a runtime dependency for `bin/run-model`.
- Hardcoding physical LAN hostnames or non-standard per-tier ports in committed config.

---

## 3. Constraints & Verified Upstream Facts

- **Bash & Repo Conventions:** All scripts use `#!/usr/bin/env bash`, `set -e;`, quoted expansions `"${VAR:-default}"`, and `repo_root` relative resolution. Zero external OpenCode plugin dependencies.
- **Verified Hugging Face & Serving Specifics (inspected 2026-12-23):**
  1. **`unsloth/GLM-5.3-Flash-GGUF` (`high`):**
     - Split shard counts vary per quantization: `UD-Q2_K_XL` (4 parts), `UD-Q3_K_XL` (4 parts), `UD-Q4_K_XL` (6 parts), `UD-Q5_K_XL` (6 parts), `UD-Q6_K_XL` (7 parts), and **`Q8_0`** (8 parts — there is no `UD-Q8_K_XL` directory).
     - `mmproj-BF16.gguf` lives at repo root.
     - Recommended sampling: `temp=1.0`, `top_p=0.95`. Supports `reasoning_effort` (`low`, `high`, `max`) via `--chat-template-kwargs`. Native MTP works in recent `llama.cpp` without a separate draft file (`n=2` max recommended).
  2. **`unsloth/gemma-4-26B-A4B-it-GGUF` (`low`):**
     - Single-file GGUFs (`num_parts=1`) at repo root: `gemma-4-26B-A4B-it-UD-Q{2,3,4,5,6,8}_K_XL.gguf`, plus `mmproj-BF16.gguf` and `MTP/mtp-gemma-4-26B-A4B-it-Q8_0.gguf`.
     - Recommended sampling: `temp=1.0`, `top_p=0.95`, `top_k=64`.
     - **Thinking toggle uses `--chat-template-kwargs '{"enable_thinking":false}'` (or `true`)**, *not* `reasoning_effort`.
  3. **`Qwen/Qwen4-35B-A3B-FP8` (`medium --vllm` Linux default):**
     - Official `recipes.vllm.ai` DGX Spark GB10 recipe uses: `VLLM_USE_RUST_FRONTEND=1`, `--enable-prefix-caching`, `--tensor-parallel-size 1`, `--disable-flashinfer-autotune`, `--kv-cache-dtype nvfp4`, `--attention-config.indexer_kv_dtype fp8`, `--gpu-memory-utilization 0.75`, `--enable-auto-tool-choice`, `--tool-call-parser qwen4`, `--reasoning-parser qwen4`, and `--speculative-config '{"method":"mtp","num_speculative_tokens":3,"index_share_for_mtp_iteration":true}'`.
     - Does **not** use `--quantization-config '{"targets":{"*lm_head":...}}'` (that override is specific to `primitive-ai/Qwen4-35B-A3B-NVFP4A16`).
     - Vision on DGX Spark still requires NVIDIA driver R595+ (pass `-- --language-model-only` on R580).
  4. **`mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (`medium --vllm` Darwin default):**
     - Unchanged: `GPU_MEMORY_UTILIZATION=0.60`, auto-downloaded `Qwen/Qwen4-35B-A3B` `tokenizer-compat/chat_template.jinja`, `qwen3_coder`/`qwen3` parsers, text-only without MTP/prefix caching pending upstream `vllm-metal#1485`.
- **OpenCode V2 Contracts:** `tests/test_opencode_agents_skills.py` validates `opencode.json` (`REQUIRED_LOCAL_PROVIDERS`, `model-curator` plugin, `policies`, `agents`) and forbids `model` in agent frontmatter. `model-curator` requires omitting `"name"` on config models that should display the `[Local]` suffix.

---

## 4. Approaches Considered

| Approach | Summary | Tradeoffs | Verdict |
|---|---|---|---|
| **1. Pure-Bash Model Profiles (`lib/models/<tier>.sh`)** | One Bash file per tier/purpose exposing static metadata variables + resolution/flag hooks sourced by `bin/run-model` and `lib/run-model-*.sh`. | **Pros:** Zero new dependencies; handles non-uniform model quirks (`Q8_0` path & per-quant shard counts on GLM, `enable_thinking` vs. `reasoning_effort`, checkpoint-specific vLLM flags) cleanly; preserves array quoting for `exec` and `--dry-run`. **Cons:** Metadata lives in Bash variables/functions rather than JSON. | **Selected** |
| **2. Declarative JSON Catalog (`lib/models.json` + `jq`)** | Store all model repos, shard counts, and flags in JSON parsed by `jq`. | **Pros:** Machine-readable from Python (`bin/test-model`). **Cons:** Adds `jq` as a runtime dependency to `bin/run-model`; awkward for conditional platform/override logic. | Rejected |
| **3. Inline `case` blocks in `lib/run-model-*.sh`** | Keep model logic inside `lib/run-model-llama-dot-cpp.sh` and `lib/run-model-vllm.sh`. | **Pros:** Smallest initial diff. **Cons:** Unmaintainable once 4+ LLMs and multiple quant/platform variants share one file. | Rejected |

---

## 5. Architecture, Components & Data Flow

### 5.1 Repository Layout

```text
bin/
  run-model                       # Thin CLI parser, validation, profile loader, backend dispatcher
  download-model                  # Single-file HF GGUF/mmproj downloader (unchanged)
  test-model                      # NEW: Stdlib Python live endpoint smoke/capability validator

lib/
  models/                         # NEW: Per-tier/purpose declarative Bash profiles
    high.sh                       # jzaleski/high (GLM-5.3-Flash 320B-A18B)
    medium.sh                     # jzaleski/medium (Qwen4-35B-A3B: llama.cpp + vLLM Linux/Darwin)
    low.sh                        # jzaleski/low (Gemma 4 26B-A4B)
    text.sh                       # jzaleski/text (Mistral-Small-3.2-24B)
    transcription.sh              # jzaleski/transcription (Whisper Turbo)
  run-model-llama-dot-cpp.sh      # Shared llama-server / llama-cli & --download-only runner
  run-model-vllm.sh               # Shared vLLM runner delegating model/flags to profile
  run-model-whisper.sh            # Whisper runner reading profile defaults
  whisper_server.py               # Unchanged

home/.config/opencode/
  opencode.json                   # local-high, local-medium, local-low, local-text + curator labels

tests/
  test_run_model.sh               # Updated for high/medium/low/text/transcription & --download-only
  test_vllm.sh                    # Updated for medium --vllm (FP8 default + NVFP4 override + Darwin)
  test_opencode_agents_skills.py  # Updated REQUIRED_LOCAL_PROVIDERS & provider assertions
  test_model_smoke.py             # NEW: Offline unit tests for bin/test-model using mock HTTP server
  test_opencode_wrapper.sh        # Updated if any test fixtures mention local-multi
  test_whisper_server.py          # Regression coverage
```

### 5.2 Profile Interface (`lib/models/<purpose>.sh`)

`bin/run-model` parses CLI arguments **without pre-populating model-specific defaults** (tracking explicit user overrides via empty-string checks or `*_set="true"` flags), validates that `purpose` is one of `high|medium|low|text|transcription`, sources `lib/models/${purpose}.sh`, and verifies the requested backend (`--vllm` / `--cli`) is supported by `PROFILE_BACKENDS`.

Each profile defines:

1. **Static Metadata:**
   - `PROFILE_NAME`: `"high" | "medium" | "low" | "text" | "transcription"`
   - `PROFILE_ALIAS`: `"jzaleski/<name>"`
   - `PROFILE_BACKENDS`: space-separated supported backends (e.g., `"llama.cpp"`, `"llama.cpp vllm"`, `"whisper"`)
   - `PROFILE_DEFAULT_PORT`: `"8080"` (`"8765"` for `transcription`)
   - `PROFILE_DEFAULT_CTX_SIZE`: `"65536"`
   - `PROFILE_CAPABILITIES`: comma-separated capability list (e.g., `"text,image,tools,reasoning"`, `"text,tools"`, `"audio"`)

2. **Profile Hooks:**
   - `profile_resolve_gguf "<quantization>"` (for `llama.cpp` profiles):
     - Sets `hf_repo`, `hf_base` (relative HF path for part 1 or base name), `base_model` (local base path without part suffix), `model` (actual file path to pass `--model`), `num_parts`, `mmproj_hf_filename` (e.g., `"mmproj-BF16.gguf"` or `""`), and `mtp_hf_filename` (optional external MTP file path on HF or `""`).
     - Supports legacy flat-cache fallback where applicable (e.g., `text.sh` preserving `${MODELS_DIR}/unsloth/<file>` lookup if already present).
   - `profile_apply_llama_defaults`:
     - Populates `port`, `temp`, `top_k`, `top_p`, `min_p`, `presence_penalty`, `repeat_penalty`, `batch_size`, `ubatch_size`, `cache_type_k`, `cache_type_v`, `cache_ram`, `lazy_mode`, `fit_mode`, `reasoning`, `reasoning_effort`, `chat_template_kwargs`, `speculative`, `spec_type`, `draft_max`, and `mmproj_required` — **only when not already set by env/CLI flags**.
     - `lib/run-model-llama-dot-cpp.sh` only appends optional tuning flags (`--cache-ram`, `--lazy-mode`, `--fit`, `--presence-penalty`, `--reasoning`, `--reasoning-effort`, `--chat-template-kwargs`, `--mmproj`) when the corresponding variable is non-empty, preserving exact flag sets per profile without cross-model leakage.
     - Computes profile-appropriate `--chat-template-kwargs` when `chat_template_kwargs` was not explicitly supplied on CLI:
       - `medium` / `high`: `{"reasoning_effort":"<effort>"}` when reasoning is enabled (or `{"reasoning_effort":"none"}` / omitted when `--no-reasoning`, paired with `--reasoning off`).
       - `low`: `{"enable_thinking":true}` when `--reasoning on`, `{"enable_thinking":false}` when `reasoning=off` (default).
   - `profile_resolve_vllm "<vllm_os>"` & `profile_append_vllm_flags "<vllm_os>" "<resolved_model>"` (for `vllm`-capable profiles, i.e., `medium.sh`):
     - Sets OS-specific default model, `gpu_memory_utilization` default (`0.75` Linux, `0.60` Darwin), parsers (`qwen4` Linux, `qwen3_coder`/`qwen3` Darwin), `VLLM_USE_RUST_FRONTEND` (`1` Linux, `""` Darwin), and Darwin chat-template download coordinates.
     - Appends checkpoint-specific flags cleanly:
       - `Qwen/Qwen4-35B-A3B-FP8` (Linux default): `--enable-prefix-caching`, `--disable-flashinfer-autotune`, `--kv-cache-dtype nvfp4`, `--attention-config.indexer_kv_dtype fp8`, and `--speculative-config` (`mtp`, `num_speculative_tokens=${draft_max:-3}`, `index_share_for_mtp_iteration=true`) unless `--no-speculative`.
       - `primitive-ai/Qwen4-35B-A3B-NVFP4A16` (explicit `-m`): same Spark flags **plus** `--quantization-config '{"targets":{"*lm_head":{"weight":"int4_per_group_32_asym"}}}'`.
       - Any other custom `-m` HF repo/local dir on Linux: `--enable-prefix-caching` + parsers (without forcing `NVFP4A16` `*lm_head` quantization or unverified KV cache overrides unless explicitly passed via `-- <extra args>`).

### 5.3 Per-Tier Profile Specifications

#### `high` (`lib/models/high.sh`)
- **Alias:** `jzaleski/high`
- **Repository:** `unsloth/GLM-5.3-Flash-GGUF`
- **Quantizations (`-q 2|3|4|5|6|8`, default `4`):**
  - `2` → `UD-Q2_K_XL/GLM-5.3-Flash-UD-Q2_K_XL.gguf` (`num_parts=4`)
  - `3` → `UD-Q3_K_XL/GLM-5.3-Flash-UD-Q3_K_XL.gguf` (`num_parts=4`)
  - `4` → `UD-Q4_K_XL/GLM-5.3-Flash-UD-Q4_K_XL.gguf` (`num_parts=6`)
  - `5` → `UD-Q5_K_XL/GLM-5.3-Flash-UD-Q5_K_XL.gguf` (`num_parts=6`)
  - `6` → `UD-Q6_K_XL/GLM-5.3-Flash-UD-Q6_K_XL.gguf` (`num_parts=7`)
  - `8` → `Q8_0/GLM-5.3-Flash-Q8_0.gguf` (`num_parts=8`)
- **Vision:** `mmproj-BF16.gguf` → `${expanded_base%.gguf}.mmproj` (required/auto-downloaded).
- **Defaults:** `ctx_size=65536`, `batch_size=2048`, `ubatch_size=512`, `cache_type_k=f16`, `cache_type_v=f16`, `load_mode=mmap`, `lazy_mode=off`, `fit_mode=off`, `temp=1.0`, `top_p=0.95`, `top_k=-1`, `min_p=0.0`, `repeat_penalty=1.0`, `reasoning=on`, `reasoning_effort=high`, `speculative=false` (opt-in via `--speculative` → `draft-mtp`, `draft_max=2`).

#### `medium` (`lib/models/medium.sh`)
- **Alias:** `jzaleski/medium`
- **GGUF Repository (`llama.cpp`):** `unsloth/Qwen4-35B-A3B-GGUF`, `num_parts=2` across `-q 2|3|4|5|6|8` (default `4`), `mmproj-BF16.gguf`, optional external `MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf`.
- **GGUF Defaults:** `ctx_size=65536`, `batch_size=2048`, `ubatch_size=512`, `cache_type_k=f16`, `cache_type_v=f16`, `load_mode=mmap`, `lazy_mode=off`, `temp=1.0`, `top_k=20`, `top_p=0.95`, `min_p=0.0`, `presence_penalty=0.0`, `repeat_penalty=1.0`, `reasoning=on`, `reasoning_effort=high`, `speculative=true`, `spec_type=draft-mtp`, `draft_max=2`.
- **vLLM (`--vllm`):**
  - Linux/CUDA default: `Qwen/Qwen4-35B-A3B-FP8`, `GPU_MEMORY_UTILIZATION=0.75`, `ctx_size=65536`, `VLLM_USE_RUST_FRONTEND=1`, `qwen4`/`qwen4` parsers, NVFP4 KV cache, FP8 indexer, MTP-3.
  - Darwin/arm64 default: `mlx-community/Qwen4-35B-A3B-oQ4e-mtp`, `GPU_MEMORY_UTILIZATION=0.60`, `ctx_size=65536`, `qwen3_coder`/`qwen3` parsers, auto-fetched `Qwen/Qwen4-35B-A3B` `tokenizer-compat/chat_template.jinja`.

#### `low` (`lib/models/low.sh`)
- **Alias:** `jzaleski/low`
- **Repository:** `unsloth/gemma-4-26B-A4B-it-GGUF`
- **Quantizations (`-q 2|3|4|5|6|8`, default `4`):** single-file GGUFs (`num_parts=1`) `gemma-4-26B-A4B-it-UD-Q{2,3,4,5,6,8}_K_XL.gguf` (saved under `${MODELS_DIR}/${hf_repo}/UD-Q<q>_K_XL/...` or `${MODELS_DIR}/${hf_repo}/...` consistently; using `${MODELS_DIR}/${hf_repo}/gemma-4-26B-A4B-it-UD-Q<q>_K_XL.gguf` directly mirrors the HF repo layout).
- **Vision:** `mmproj-BF16.gguf` → `${expanded_model%.gguf}.mmproj` (required/auto-downloaded).
- **Defaults:** `ctx_size=65536`, `batch_size=2048`, `ubatch_size=512`, `cache_type_k=q8_0`, `cache_type_v=q8_0`, `load_mode=mmap`, `fit_mode=off`, `temp=1.0`, `top_p=0.95`, `top_k=64`, `min_p=0.0`, `repeat_penalty=1.0`, `reasoning=off`, `chat_template_kwargs='{"enable_thinking":false}'`, `speculative=false` (opt-in via `--speculative` → `draft-mtp`, `draft_max=2`, optional `MTP/mtp-gemma-4-26B-A4B-it-Q8_0.gguf`).

#### `text` (`lib/models/text.sh`) & `transcription` (`lib/models/transcription.sh`)
- Exact functional parity with existing `text` (Mistral-Small 3.2 24B, `ngram-mod` / `draft-simple`, `temp=0.15`, `q8_0` KV cache, `--cache-ram 8192`, optional local `.mmproj`) and `transcription` (Whisper Turbo on port `8765`).

### 5.4 `--download-only` for `llama.cpp`

`bin/run-model` permits `--download-only` for both `llama.cpp` profiles (`high`, `medium`, `low`, `text`) and `--vllm`:
- If `--model <custom_local_path>` is passed with `--download-only` and no HF artifact is targeted, exit 1 with a clear error (matching `run-model-vllm.sh`).
- With `--dry-run --download-only`: print the `bin/download-model` invocations for every GGUF shard + `mmproj` (if `mmproj_required=true`) + `draft_model` (if explicitly requested and missing) and exit 0.
- Without `--dry-run`: execute `require_split_model` + `require_model` for `mmproj` (and `draft_model` if requested) and exit 0 without checking for `llama-server` / `llama-cli`.

### 5.5 OpenCode Integration (`home/.config/opencode/opencode.json`)

Remove `local-multi` entirely and define four local OpenAI-compatible providers (`local-high`, `local-medium`, `local-low`, `local-text`), all templated identically with `http://server-hostname-or-ip:server-port/v1`:

```json
"local-high": {
  "package": "@opencode/ai/providers/openai-compatible",
  "name": "local-high",
  "settings": { "baseURL": "http://server-hostname-or-ip:server-port/v1" },
  "models": {
    "jzaleski/high": {
      "limit": { "context": 65536, "input": 57344, "output": 8192 },
      "capabilities": { "input": ["text", "image"], "output": ["text"], "tools": true }
    }
  }
}
```
- `local-medium` (`jzaleski/medium`): `65536` / `57344` / `8192`, `input: ["text", "image"]`, `tools: true`.
- `local-low` (`jzaleski/low`): `65536` / `57344` / `8192`, `input: ["text", "image"]`, `tools: true`.
- `local-text` (`jzaleski/text`): `65536` / `57344` / `8192`, `input: ["text"]`, `tools: true`.
- `plugins[0].options.labels`: `"local-high": "Local"`, `"local-medium": "Local"`, `"local-low": "Local"`, `"local-text": "Local"` (alongside `"amazon-bedrock": "Bedrock"`, `"google-vertex": "Vertex AI"`).

### 5.6 Live Smoke & Capability Test CLI (`bin/test-model`)

A stdlib-only Python 3 executable (`bin/test-model`) supporting:
- `bin/test-model <high|medium|low|text|transcription>` or `bin/test-model --all`
- `--url <base_url>` (defaults: `http://127.0.0.1:8080/v1` for LLMs, `http://127.0.0.1:8765` for `transcription`)
- Per-tier overrides for `--all` (multi-host / multi-port testing): `--high-url`, `--medium-url`, `--low-url`, `--text-url`, `--transcription-url` (and matching env vars `TEST_MODEL_HIGH_URL`, `TEST_MODEL_MEDIUM_URL`, `TEST_MODEL_LOW_URL`, `TEST_MODEL_TEXT_URL`, `TEST_MODEL_TRANSCRIPTION_URL`)
- `--model <id>` (defaults to `jzaleski/<tier>` or `turbo`)
- `--text-only` (skips single-image and multi-image checks on text-only deployments such as `medium --vllm` on macOS or R580)
- `--concurrency <n>` (default `4`), `--context-tokens <n>` (bounded prompt probe, default `4096`), `--timeout <s>`
- `--json` (machine-readable summary)

**LLM validation matrix:**
1. Model discovery (`GET /v1/models` lists target alias)
2. Basic non-streaming chat completion
3. Streaming SSE chat completion (`[DONE]` + content/reasoning chunks)
4. Single-image vision completion (in-memory generated valid PNG `data:image/png;base64,...`, skipped on `text` or `--text-only`)
5. Multi-image vision completion (two distinct generated PNGs, skipped on `text` or `--text-only`)
6. Structured JSON output (`response_format: {"type": "json_object"}`, parsed with `json.loads`)
7. Tool calling + tool-result continuation (`tools` schema → `tool_calls` → `role: "tool"` message → final response)
8. Multi-turn reasoning / state retention
9. Context-window / long-prompt handling
10. Concurrent request completion (`ThreadPoolExecutor` verifying N parallel completions succeed without error)

**Transcription validation matrix:**
1. `GET /health`
2. `GET /v1/models`
3. `POST /v1/audio/transcriptions` using an in-memory stdlib `wave` file upload (`multipart/form-data`).

---

## 6. Error Handling & Testing Approach

### Error Handling
- **Removed `multi` purpose:** Passing `multi`, `--multi`, or `--purpose multi` fails fast with exit 1 and an error listing valid targets (`high`, `medium`, `low`, `text`, `transcription`).
- **Unsupported backend/flags:** Passing `--vllm` for `high`, `low`, `text`, or `transcription` fails fast with exit 1 citing supported targets (`medium`). Passing `--cli` with `--vllm` or `transcription` fails fast with exit 1.
- **Missing local artifacts / binaries:** `--download-only` fails fast when given a local `-m` path; missing `llama-server`/`llama-cli`/`vllm`/`hf` produces actionable setup instructions.
- **Partial downloads:** `bin/download-model` removes partial files on curl error; `run-model-vllm.sh` only writes `.download-complete` after all `hf download` steps succeed.

### Testing Approach
1. **`tests/test_run_model.sh`:** Update existing `multi` tests to `medium` (and assert `multi`/`--multi` exits 1), add thorough `--dry-run`, `--download-only --dry-run`, quant (`2|3|4|5|6|8`), split-part, `mmproj`, reasoning-flag (`reasoning_effort` vs. `enable_thinking`), and custom `-m` coverage for `high`, `medium`, `low`, `text`, and `transcription`.
2. **`tests/test_vllm.sh`:** Update `multi --vllm` tests to `medium --vllm`; verify Linux/CUDA default switches to `Qwen/Qwen4-35B-A3B-FP8` with `GPU_MEMORY_UTILIZATION=0.75` and omits `NVFP4A16`'s `*lm_head` `--quantization-config`; verify explicit `-m primitive-ai/Qwen4-35B-A3B-NVFP4A16` retains `--quantization-config`; verify custom `-m` does not inherit checkpoint-specific overrides; verify Darwin `vllm-metal` remains unchanged under `medium --vllm`.
3. **`tests/test_opencode_agents_skills.py`:** Update `REQUIRED_LOCAL_PROVIDERS` to `("local-high", "local-medium", "local-low", "local-text")`, remove `local-multi`, and assert model IDs, `baseURL` placeholders, limits, capabilities, and `model-curator` labels.
4. **`tests/test_model_smoke.py`:** New `unittest` suite spinning up an ephemeral local `http.server` mocking OpenAI + Whisper endpoints (including error cases and `--text-only`) to test `bin/test-model` completely offline.
5. **`tests/test_opencode_wrapper.sh` & `tests/test_whisper_server.py`:** Full regression run.

---

## 7. What Was Decided vs. Author's Calls

### Explicitly Decided with User
- **Architecture:** Approach 1 (`lib/models/*.sh` pure-Bash profiles + modular backend runners).
- **No backwards compatibility:** Complete removal of `multi`, `--multi`, `jzaleski/multi`, and `local-multi` across CLI, config, tests, and docs.
- **Default precision & context:** `Q4` (`UD-Q4_K_XL`, `-q 4`) and `65536` default context across `high`, `medium` (GGUF), `low`, and `text`.
- **`medium --vllm` Linux default:** Adopt vLLM’s official DGX Spark GB10 FP8 recommendation (`Qwen/Qwen4-35B-A3B-FP8`, `GPU_MEMORY_UTILIZATION=0.75`).
- **Ports & OpenCode templating:** Keep port `8080` as the universal LLM default (`8765` for `transcription`) and template all four OpenCode local providers with `http://server-hostname-or-ip:server-port/v1`.
- **Scope:** Include `bin/test-model` within this unified design.

### Author's Calls (Settled for Builder Clarity)
- **`N_GPU_LAYERS` default:** Normalize `bin/run-model` fallback from `999` to `-1` to match `--help`, `README.md`, and `AGENTS.md` (both mean offload all layers in `llama.cpp`; `-1` is documented everywhere).
- **`low` (`Gemma 4 26B-A4B`) KV cache & reasoning default:** Default `low` to `q8_0` KV cache (`--cache-type-k q8_0 --cache-type-v q8_0`) to maximize headroom on 32 GB RTX 5090 alongside `65536` context, and default thinking off (`--reasoning off`, `--chat-template-kwargs '{"enable_thinking":false}'`) for low-latency tier routing, toggleable via `--reasoning on`.
- **`high` (`GLM-5.3-Flash`) speculative decoding default:** Default `speculative=false` initially (`--speculative` opts into native `draft-mtp` with `draft_max=2`) so initial Mac Studio bring-up isolates model/vision behavior cleanly before enabling MTP.
- **Explicit `NVFP4A16` fallback under `medium --vllm`:** Passing `-m primitive-ai/Qwen4-35B-A3B-NVFP4A16` automatically applies the shared INT4 `lm_head` `--quantization-config`, rather than adding a new single-use CLI flag.
- **Local `low` GGUF path:** Store `gemma-4-26B-A4B-it-UD-Q*.gguf` directly under `${MODELS_DIR}/unsloth/gemma-4-26B-A4B-it-GGUF/` (matching HF repo root, since Gemma 4 files live at root rather than in `UD-Q*_K_XL/` subdirectories).
- **`bin/test-model` implementation:** Pure Python 3 stdlib (`urllib.request`, `json`, `wave`, `zlib`/`struct` for minimal PNG generation, `concurrent.futures.ThreadPoolExecutor`) so zero external packages are added to `requirements.txt`.
