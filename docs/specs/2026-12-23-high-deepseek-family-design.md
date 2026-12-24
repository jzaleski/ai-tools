# Design: High-Tier Model Family Selection (`--family`) & DeepSeek-V4.1-Flash-1214 Support

- **Date:** 2026-12-23
- **Branch:** `feat/high-deepseek-family`
- **Status:** Draft — awaiting user review

---

## 1. Intent & Why

The `high` tier (`jzaleski/high` on port `8080`) currently maps exclusively to `unsloth/GLM-5.3-Flash-GGUF` (320B-A18B MoE). **DeepSeek-V4.1-Flash-1214** (~763B MoE + Engram conditional memory) is also viable on a Mac Studio M3 Ultra because its Engram n-gram table streams on demand from SSD via `mmap`, leaving active RAM/VRAM usage comparable to GLM while offering strong reasoning, coding, and agentic tool-calling performance.

This design introduces a generic `--family <name>` selector on `bin/run-model` and extends `lib/models/high.sh` to support both **`glm`** (default, unchanged) and **`deepseek`** (`unsloth/DeepSeek-V4.1-Flash-1214-GGUF`) under the shared `jzaleski/high` alias, while validating missing quantizations per family (e.g., rejecting `-q 5` and `-q 6` on `deepseek`) and falling back to standard `Q8_0` where no mainline-compatible `UD-Q8_K_XL` exists.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- Add `--family <name>` (and `FAMILY` env var fallback) to `bin/run-model` with declarative profile metadata (`PROFILE_SUPPORTED_FAMILIES`, `PROFILE_DEFAULT_FAMILY`).
- Keep **`glm`** as the default `high` family with zero behavioral or flag changes to existing `bin/run-model high` invocations.
- Add **`deepseek`** (`unsloth/DeepSeek-V4.1-Flash-1214-GGUF`) under `high` (`jzaleski/high`), keeping universal `-q 4` and `-c 65536` defaults and full override support (`-q`, `-c`, `-H`, `-p`, sampling, reasoning, `--download-only`, `--cli`, `--dry-run`).
- Validate quantizations per family so missing variants fail fast with actionable errors (rejecting `-q 5` and `-q 6` for `deepseek`), while using `UD-Q<q>_K_XL` where available and falling back to mainline-compatible `Q8_0` for `-q 8` on both `glm` and `deepseek`.
- Add first-class `override_tensor` (`--override-tensor` / `--no-override-tensor` / `OVERRIDE_TENSOR`) plumbing in `bin/run-model` and `lib/run-model-llama-dot-cpp.sh` so DeepSeek's Engram CPU tensor override (`per_layer_token_embd.weight=CPU`) is cleanly modeled and overridable without leaking into other tiers or `glm`.
- Update `tests/test_run_model.sh`, `README.md`, and `AGENTS.md`.

### Non-Goals
- Adding `--family` variants to `medium`, `low`, `text`, or `transcription` (those tiers will explicitly reject `--family` until families are added to them).
- Supporting non-numeric quant tags (`IQ1_S`, `IQ1_M`, `IQ2_XXS`, `IQ3_S`, `IQ3_XXS`) or `UD-Q8_K_XL` (which uses MXFP8 and is incompatible with mainline `llama.cpp`).
- External Engram table swapping (`--ple`) or DSpark speculative decoding (`dspark-DeepSeek-V4.1-Flash-1214-Q8_0.gguf`, which targets Unsloth/custom runtimes; `speculative` remains `false` by default for mainline `llama.cpp`).
- Running `glm` and `deepseek` simultaneously on the same host or modifying `home/.config/opencode/opencode.json` / `bin/test-model` (both families serve as `jzaleski/high` on port `8080`).

### Anti-Goals
- Leaking DeepSeek flags (`--lazy-mode on`, `--override-tensor per_layer_token_embd.weight=CPU`, `--top-k 0`, `--top-p 1.0`, numeric `{"reasoning_effort":75}`) into `glm`, `medium`, `low`, or `text`.
- Breaking existing `bin/run-model high -q 8` support for `glm` (`Q8_0`).
- Passing invalid numeric strings (e.g., `75`) to `llama-server --reasoning-effort`, which only accepts symbolic levels (`minimal`, `low`, `medium`, `high`, `xhigh`, `max`, `default`).

---

## 3. Constraints & Verified Upstream Facts

- **Verified `unsloth/DeepSeek-V4.1-Flash-1214-GGUF` Hugging Face Layout (inspected 2026-12-23):**
  - Available bit-widths matching `-q <2|3|4|5|6|8>`:
    - `-q 2` → `UD-Q2_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q2_K_XL.gguf` (**7 shards**, `00001-of-00007`..`00007-of-00007`)
    - `-q 3` → `UD-Q3_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q3_K_XL.gguf` (**8 shards**, `00001-of-00008`..`00008-of-00008`)
    - `-q 4` → `UD-Q4_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL.gguf` (**9 shards**, `00001-of-00009`..`00009-of-00009`)
    - `-q 5` → **does not exist** (error)
    - `-q 6` → **does not exist** (error)
    - `-q 8` → `Q8_0/DeepSeek-V4.1-Flash-1214-Q8_0.gguf` (**9 shards**, `00001-of-00009`..`00009-of-00009`; `UD-Q8_K_XL` is excluded because its MXFP8 Engram table requires Unsloth's fork rather than mainline `llama.cpp`)
  - Multimodal projector at repo root: `mmproj-BF16.gguf` (~972 MB).
- **Verified `llama-server` Flag Constraints (inspected local build):**
  - `-lzm, --lazy-mode on`: enables on-demand SSD reading of Engram tensors.
  - `-ot, --override-tensor "per_layer_token_embd.weight=CPU"`: keeps Engram embedding lookup on CPU/mmap.
  - `--reasoning-effort LEVEL`: accepts `'default'`, `'minimal'`, `'low'`, `'medium'`, `'high'`, `'xhigh'`, `'max'` (not integers). DeepSeek's Jinja template reads `--chat-template-kwargs '{"reasoning_effort":75}'` (or `{"enable_thinking":false}` when thinking is disabled).
- **Bash & Repo Conventions:** `#!/usr/bin/env bash`, `set -e;`, quoted expansions `"${VAR:-default}"`, zero new dependencies.

---

## 4. Approaches Considered

| Approach | Summary | Tradeoffs | Verdict |
|---|---|---|---|
| **1. Declarative `--family` contract in `bin/run-model` + dual-family `lib/models/high.sh` + first-class `override_tensor`** | Add `PROFILE_SUPPORTED_FAMILIES` / `PROFILE_DEFAULT_FAMILY`, switch on `family` inside `lib/models/high.sh`, and add `override_tensor` (`--override-tensor` / `--no-override-tensor`) to `bin/run-model` & `lib/run-model-llama-dot-cpp.sh`. | **Pros:** Preserves flat `lib/models/<tier>.sh` layout; all `llama-server` tuning flags remain explicitly overridable; trivially extensible to future families on any tier. **Cons:** `lib/models/high.sh` grows to ~120 lines. | **Selected** |
| **2. Sub-profile files (`lib/models/high/{glm,deepseek}.sh`)** | `high.sh` dispatches by sourcing `lib/models/high/${family}.sh`. | **Pros:** Tiny per-family files. **Cons:** Breaks flat one-file-per-tier layout under `lib/models/` for just 2 families. | Rejected |
| **3. Generic `profile_extra_llama_args` hook** | Append `--override-tensor ...` via an untyped profile hook instead of first-class `override_tensor`. | **Pros:** Minimal diff in `bin/run-model`. **Cons:** Breaks consistent CLI/env override precedent used for `lazy_mode`, `fit_mode`, and `cache_type_k/v`. | Rejected |

---

## 5. Architecture, Components & Data Flow

### 5.1 `bin/run-model` CLI & Family Validation
- Add state variables:
  - `family="${FAMILY:-""}";`
  - `override_tensor="${OVERRIDE_TENSOR:-""}";`
  - `override_tensor_cli="";`
- Add CLI flags:
  - `--family <name>` / `--family=<name>` (sets `family`).
  - `--override-tensor <spec>` / `--override-tensor=<spec>` (sets `override_tensor` and `override_tensor_cli="true"`).
  - `--no-override-tensor` (clears `override_tensor=""` and sets `override_tensor_cli="true"`).
- Add helper `profile_supports_family()` (paralleling `profile_supports_backend()`).
- Immediately after `source "${profile_path}"`:
  - If `PROFILE_SUPPORTED_FAMILIES` is empty/unset and `[[ -n "${family}" ]]`: fail fast with exit 1 (`Error: --family is not supported for '${purpose}' (got '${family}').`).
  - If `PROFILE_SUPPORTED_FAMILIES` is non-empty:
    - Apply default: `family="${family:-${PROFILE_DEFAULT_FAMILY:-}}"`.
    - Validate via `profile_supports_family "${family}"`; on failure, exit 1 (`Error: unsupported family '${family}' for '${purpose}'. Supported: ${PROFILE_SUPPORTED_FAMILIES// /, }.`).
- Update `print_help` to document `--family`, `--override-tensor`, `--no-override-tensor`, and both `high` families.

### 5.2 `lib/run-model-llama-dot-cpp.sh`
- No structural changes to download or `--dry-run` flows; `require_split_model`, per-tag `.mmproj` resolution (`${expanded_base%.gguf}.mmproj`), and `--download-only` work identically for 7/8/9-part DeepSeek shards.
- Emit `--override-tensor "${override_tensor}"` in `cmd_args` whenever `[[ -n "${override_tensor}" ]]`.

### 5.3 `lib/models/high.sh`
- Metadata:
  - `PROFILE_NAME="high"`
  - `PROFILE_ALIAS="jzaleski/high"`
  - `PROFILE_BACKENDS="llama.cpp"`
  - `PROFILE_DEFAULT_PORT="8080"`
  - `PROFILE_DEFAULT_CTX_SIZE="65536"`
  - `PROFILE_CAPABILITIES="text,image,tools,reasoning"`
  - `PROFILE_SUPPORTED_FAMILIES="glm deepseek"`
  - `PROFILE_DEFAULT_FAMILY="glm"`

- **`profile_resolve_gguf` (switches on `${family:-glm}`):**
  - **`glm`:** (unchanged)
    - `hf_repo="unsloth/GLM-5.3-Flash-GGUF"`, `mmproj_hf_filename="mmproj-BF16.gguf"`, `mtp_hf_filename=""`
    - `2` (4 parts, `UD-Q2_K_XL`), `3` (4 parts, `UD-Q3_K_XL`), `4` (6 parts, `UD-Q4_K_XL`), `5` (6 parts, `UD-Q5_K_XL`), `6` (7 parts, `UD-Q6_K_XL`), `8` (8 parts, `Q8_0`)
  - **`deepseek`:**
    - `hf_repo="unsloth/DeepSeek-V4.1-Flash-1214-GGUF"`, `mmproj_hf_filename="mmproj-BF16.gguf"`, `mtp_hf_filename=""`
    - `2` → `num_parts="7"`, `hf_base="UD-Q2_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q2_K_XL.gguf"`
    - `3` → `num_parts="8"`, `hf_base="UD-Q3_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q3_K_XL.gguf"`
    - `4` → `num_parts="9"`, `hf_base="UD-Q4_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL.gguf"`
    - `8` → `num_parts="9"`, `hf_base="Q8_0/DeepSeek-V4.1-Flash-1214-Q8_0.gguf"`
    - `5|6|*` → `echo "Error: unsupported quantization '${quant}' for high profile (family 'deepseek'). Supported: 2, 3, 4, 8." >&2; exit 1;`

- **`profile_apply_llama_defaults` (switches on `${family:-glm}`):**
  - **`glm`:** (unchanged)
    - `port=8080`, `temp=1.0`, `top_p=0.95`, `top_k=-1`, `min_p=0.0`, `repeat_penalty=1.0`, `batch_size=2048`, `ubatch_size=512`, `cache_type_k=f16`, `cache_type_v=f16`, `lazy_mode=off`, `fit_mode=off`, `reasoning=on`, `reasoning_effort=high`, `speculative=false`, `spec_type=draft-mtp`, `draft_max=2`, `mmproj_required=true`, `override_tensor` untouched unless set via CLI/env.
    - When `chat_template_kwargs_cli != "true"` and `chat_template_kwargs` is empty and `reasoning != "off"`: `{"reasoning_effort":"${reasoning_effort}"}`.
  - **`deepseek`:**
    - `port="${port:-${PROFILE_DEFAULT_PORT}}"`
    - `temp="${temp:-1.0}"`, `top_p="${top_p:-1.0}"`, `top_k="${top_k:-0}"`, `min_p="${min_p:-0.0}"`
    - `repeat_penalty="${repeat_penalty:-1.0}"`
    - `batch_size="${batch_size:-2048}"`, `ubatch_size="${ubatch_size:-512}"`
    - `cache_type_k="${cache_type_k:-f16}"`, `cache_type_v="${cache_type_v:-f16}"`
    - `lazy_mode="${lazy_mode:-on}"`
    - `fit_mode="${fit_mode:-off}"`
    - If `override_tensor_cli != "true"`: `override_tensor="${override_tensor:-per_layer_token_embd.weight=CPU}"`
    - `reasoning="${reasoning:-on}"` (`reasoning_effort` left empty by default so `llama-server --reasoning-effort` is not passed an integer)
    - `speculative="${speculative:-false}"`, `spec_type="${spec_type:-draft-mtp}"`, `draft_max="${draft_max:-2}"`
    - `mmproj_required="${mmproj_required:-true}"`
    - Chat template kwargs (when `chat_template_kwargs_cli != "true"` and `chat_template_kwargs` is empty):
      - If `reasoning == "off"`: `chat_template_kwargs='{"enable_thinking":false}'`
      - Else if `[[ -n "${reasoning_effort}" ]]`:
        - If `reasoning_effort` matches `^[0-9]+$`: `chat_template_kwargs="{\"reasoning_effort\":${reasoning_effort}}"` and clear `reasoning_effort=""` so `--reasoning-effort` is not passed a raw integer to `llama-server`.
        - Else (symbolic level such as `low`, `medium`, `high`, `max`): `chat_template_kwargs="{\"reasoning_effort\":\"${reasoning_effort}\"}"` (and `--reasoning-effort "${reasoning_effort}"` is passed normally).
      - Else: `chat_template_kwargs='{"reasoning_effort":75}'`.

---

## 6. Error Handling & Testing Approach

### Error Handling
- `--family` on `medium`, `low`, `text`, or `transcription`: exits 1 before backend launch.
- Unknown `--family foo` on `high`: exits 1 listing `glm, deepseek`.
- `high --family deepseek -q 5` or `-q 6`: exits 1 with `Supported: 2, 3, 4, 8.` (applies to `--dry-run`, `--download-only`, `--cli`, and normal execution).
- `high --family deepseek -m /custom/model.gguf -q 6`: if a custom local GGUF `-m` is supplied, `profile_resolve_gguf` is skipped (consistent with existing custom `-m` override behavior across all tiers), while DeepSeek's `llama` defaults (`--lazy-mode on`, `--override-tensor`, etc.) still apply.

### Testing (`tests/test_run_model.sh`)
Add coverage alongside existing GLM `high` tests (which must all continue passing untouched):
1. `high --family deepseek --dry-run`: asserts `DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL-00001-of-00009.gguf`, `DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL.mmproj`, `--alias jzaleski/high`, `--ctx-size 65536`, `--lazy-mode on`, `--override-tensor per_layer_token_embd.weight=CPU`, `--temp 1.0`, `--top-p 1.0`, `--top-k 0`, `--min-p 0.0`, `--reasoning on`, `--chat-template-kwargs {"reasoning_effort":75}`, and asserts `--reasoning-effort` and `--spec-type` are omitted.
2. `high --family glm --dry-run`: asserts explicit `--family glm` matches default `high` (`GLM-5.3-Flash-UD-Q4_K_XL`, `--lazy-mode off`, omits `--override-tensor`).
3. `FAMILY=deepseek bin/run-model high -q 8 -c 131072 --dry-run`: asserts `Q8_0/DeepSeek-V4.1-Flash-1214-Q8_0-00001-of-00009.gguf`, `DeepSeek-V4.1-Flash-1214-Q8_0.mmproj`, and `--ctx-size 131072`.
4. `high --family deepseek -q 2` (7 parts) and `-q 3` (8 parts) `--dry-run`.
5. `high --family deepseek -q 5 --dry-run`, `-q 6 --dry-run`, and `-q 6 --download-only --dry-run`: asserts exit code 1 with clear unsupported quantization message.
6. `high --family deepseek --download-only --dry-run`: asserts 9 `bin/download-model` shard commands + `mmproj-BF16.gguf` → `DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL.mmproj`.
7. `high --family deepseek --no-reasoning --dry-run`: asserts `--reasoning off` and `--chat-template-kwargs {"enable_thinking":false}`.
8. `high --family deepseek --no-override-tensor --dry-run` and `--override-tensor custom=CPU`: asserts suppression and override of `--override-tensor`.
9. `high --family unknown --dry-run` and `text --family deepseek --dry-run`: asserts exit code 1.

---

## 7. What Was Decided vs. Author's Calls

### Explicitly Decided with User
- **Approach:** Option 1 — declarative `--family` contract in `bin/run-model`, dual-family `lib/models/high.sh`, first-class `override_tensor` in `lib/run-model-llama-dot-cpp.sh`.
- **Default family & defaults:** `high` defaults to `--family glm`; both families keep `-q 4` (`UD-Q4_K_XL`) and `-c 65536` defaults with full override support.
- **Quantization validation:** Only reject quantizations missing from the repo (`-q 5`, `-q 6` on `deepseek`); use `UD-*` when available and fall back to `Q8_0` for `-q 8` on both `glm` and `deepseek`.

### Author's Calls (Settled for Builder Clarity)
- **CLI flag naming:** Use `--family <name>` / `--family=<name>` (plus `FAMILY` env var), omitting a `-f` short flag to avoid ambiguity.
- **First-class `--override-tensor` / `--no-override-tensor`:** Added `OVERRIDE_TENSOR` env var and `--override-tensor` / `--no-override-tensor` flags in `bin/run-model` rather than hardcoding tensor overrides without an escape hatch.
- **Numeric vs. symbolic `--reasoning-effort` handling on DeepSeek:** Default DeepSeek `reasoning_effort` variable to empty so `llama-server --reasoning-effort` is omitted while `--chat-template-kwargs '{"reasoning_effort":75}'` carries the numeric default; if `--reasoning-effort <N>` is passed explicitly as digits, emit numeric JSON in `chat_template_kwargs` without passing an unsupported integer to `llama-server --reasoning-effort`.
- **Speculative decoding default:** Keep `speculative=false` for DeepSeek (matching GLM), since `dspark-DeepSeek-V4.1-Flash-1214-Q8_0.gguf` requires a DSpark-enabled runtime rather than ordinary mainline decoding.
