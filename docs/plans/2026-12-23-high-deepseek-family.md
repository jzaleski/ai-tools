# High-Tier `--family` & DeepSeek-V4.1-Flash-1214 Implementation Plan

> **For agentic workers:** Use skills/coder to implement each task. Read the full task description — don't summarize or skip steps.

**Goal:** Add `--family` model-family selection (defaulting to `glm`) to `bin/run-model` and support `unsloth/DeepSeek-V4.1-Flash-1214-GGUF` as `--family deepseek` under `high` (`jzaleski/high`).

**Architecture:** Extend `bin/run-model` with declarative `PROFILE_SUPPORTED_FAMILIES` / `PROFILE_DEFAULT_FAMILY` validation and first-class `--override-tensor` / `--no-override-tensor` (`OVERRIDE_TENSOR`) plumbing into `lib/run-model-llama-dot-cpp.sh`. Implement `deepseek` alongside `glm` inside `lib/models/high.sh` so both families share the `jzaleski/high` alias, default `-q 4` and `-c 65536`, validate per-family quantizations (rejecting `-q 5` and `-q 6` on `deepseek`, falling back to `Q8_0` for `-q 8`), and isolate DeepSeek's Engram/sampling/reasoning defaults from `glm` and all other tiers.

**Tech Stack:** Bash (`#!/usr/bin/env bash`, `set -e;`), `llama.cpp` (`llama-server` / `llama-cli`), `bin/download-model`.

**Spec:** `docs/specs/2026-12-23-high-deepseek-family-design.md`

## Global Constraints

- All Bash scripts must use `#!/usr/bin/env bash`, `set -e;`, and quoted variable expansions `"${VAR:-default}"`.
- Zero new runtime dependencies (pure Bash only; no `jq` or Python added to `bin/run-model`).
- Default quantization remains `-q 4` (`UD-Q4_K_XL`) and default context remains `-c 65536` across both `glm` and `deepseek`.
- `high` defaults to `--family glm` with zero behavioral or flag regressions to existing `bin/run-model high` invocations (including `glm -q 8` → `Q8_0/GLM-5.3-Flash-Q8_0.gguf`).
- DeepSeek-specific defaults (`--lazy-mode on`, `--override-tensor per_layer_token_embd.weight=CPU`, `--top-k 0`, `--top-p 1.0`, `{"reasoning_effort":75}`) must never leak into `glm`, `medium`, `low`, or `text`.
- Never pass a raw integer (such as `75`) to `llama-server --reasoning-effort`, which only accepts symbolic levels (`default`, `minimal`, `low`, `medium`, `high`, `xhigh`, `max`).

## Review Focus

- `--family` passed to a tier without `PROFILE_SUPPORTED_FAMILIES` (CLI `--family deepseek` or `FAMILY=deepseek` on `text`/`medium`/`low`/`transcription`) must exit `1` rather than silently ignoring it.
- Missing argument after `--family` or `--override-tensor` (e.g. `bin/run-model high --family`) must exit `1` with an explicit missing-argument error rather than an unbound variable crash.
- `high --family deepseek -q 5` and `-q 6` combined with `--download-only --dry-run` or `--cli --dry-run` must fail fast with exit `1` before printing download commands or invoking `llama-cli`.
- `high --family deepseek` with explicit `--reasoning-effort` (numeric e.g. `90` vs symbolic e.g. `max` vs omitted) must emit valid `--chat-template-kwargs` JSON and only pass `--reasoning-effort` to `llama-server` when symbolic.
- `high --family deepseek` with custom local `-m /path/to/model.gguf` must skip `profile_resolve_gguf` (even if `-q 6` or no quant is involved) and omit `--mmproj` unless a matching sidecar `.mmproj` exists, while still applying DeepSeek's `--lazy-mode on` and `--override-tensor` defaults.

---

### Task 1: Add `--family` Validation and `--override-tensor` Plumbing to `bin/run-model` and `lib/run-model-llama-dot-cpp.sh`

**Files:**
- Modify: `bin/run-model:87-204,450-566,580-607`
- Modify: `lib/run-model-llama-dot-cpp.sh:108-225`
- Test: `tests/test_run_model.sh`

**Interfaces:**
- Consumes: Optional `PROFILE_SUPPORTED_FAMILIES` (space-separated string) and `PROFILE_DEFAULT_FAMILY` (string) from `lib/models/<purpose>.sh`.
- Produces:
  - `family` global variable in `bin/run-model` (populated from `--family` or `FAMILY` env var, defaulted to `PROFILE_DEFAULT_FAMILY` when `PROFILE_SUPPORTED_FAMILIES` is non-empty).
  - `override_tensor` and `override_tensor_cli` global variables in `bin/run-model` (`--override-tensor <spec>`, `--no-override-tensor`, `OVERRIDE_TENSOR` env var).
  - `profile_supports_family "<name>"` helper in `bin/run-model` (returns `0` if in `PROFILE_SUPPORTED_FAMILIES`, `1` otherwise).
  - `--override-tensor "${override_tensor}"` emission in `lib/run-model-llama-dot-cpp.sh` when `override_tensor` is non-empty.

- [ ] **Step 1: Write the failing tests in `tests/test_run_model.sh`**

Append Tests `31a`–`31e` before the `=== Test Summary ===` block in `tests/test_run_model.sh`:

```bash
# Test 31a: --family rejected on profiles without PROFILE_SUPPORTED_FAMILIES
echo "Test 31a: --family rejected on non-family tiers";
set +e;
output=$("${RUN_MODEL}" text --family deepseek --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --family on text with exit code 1";
assert_contains "${output}" "--family is not supported for 'text'" "Error explains --family is unsupported for text";

set +e;
output=$(FAMILY=deepseek "${RUN_MODEL}" medium --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects FAMILY env var on medium with exit code 1";

# Test 31b: missing argument for --family and --override-tensor
echo "Test 31b: missing argument errors for --family and --override-tensor";
set +e;
output=$("${RUN_MODEL}" high --family 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --family with missing argument";
assert_contains "${output}" "requires an argument" "Reports missing argument for --family";

set +e;
output=$("${RUN_MODEL}" text --override-tensor 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --override-tensor with missing argument";
assert_contains "${output}" "requires an argument" "Reports missing argument for --override-tensor";

# Test 31c: --override-tensor and OVERRIDE_TENSOR plumbing on llama.cpp tiers
echo "Test 31c: --override-tensor and OVERRIDE_TENSOR plumbing";
set +e;
output=$("${RUN_MODEL}" text --override-tensor "per_layer_token_embd.weight=CPU" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "text --override-tensor --dry-run exits with code 0";
assert_contains "${output}" "--override-tensor per_layer_token_embd.weight=CPU" "Emits --override-tensor flag";

set +e;
output=$(OVERRIDE_TENSOR="blk.0.ffn=CPU" "${RUN_MODEL}" text --no-override-tensor --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "text --no-override-tensor --dry-run exits with code 0";
assert_not_contains "${output}" "--override-tensor" "--no-override-tensor suppresses OVERRIDE_TENSOR";
```

- [ ] **Step 2: Run `tests/test_run_model.sh` to verify the new tests fail**

Run: `bash tests/test_run_model.sh`
Expected: FAIL on Tests `31a`–`31c` (`unknown option '--family'` / `unknown option '--override-tensor'`).

- [ ] **Step 3: Implement `--family` and `--override-tensor` in `bin/run-model` and `lib/run-model-llama-dot-cpp.sh`**

In `bin/run-model`:
1. Add `profile_supports_family()` right after `profile_supports_backend()` mirroring its loop over `${PROFILE_SUPPORTED_FAMILIES:-}`.
2. Update `print_help()`:
   - Update `high` line to: `high                              GLM-5.3-Flash 320B-A18B (--family glm, default) or DeepSeek-V4.1-Flash-1214 (--family deepseek) with mmproj (port 8080, alias jzaleski/high)`
   - Document `--family <name>` (`Model family for supported tiers (high: glm [default], deepseek; or FAMILY)`)
   - Document `--override-tensor <spec>` and `--no-override-tensor` (`Override tensor buffer placement (or OVERRIDE_TENSOR)`)
3. Initialize `family="${FAMILY:-""}";`, `override_tensor="${OVERRIDE_TENSOR:-""}";`, and `override_tensor_cli="";` alongside the option state variables.
4. Parse `--family`, `--family=*`, `--override-tensor`, `--override-tensor=*`, and `--no-override-tensor` in the `while [[ $# -gt 0 ]]` option loop (using `if [[ $# -lt 2 ]]; then echo "Error: ${1} requires an argument." >&2; exit 1; fi` for value flags; `--no-override-tensor` sets `override_tensor=""` and `override_tensor_cli="true"`).
5. Right after `source "${profile_path}"`:
   - If `[[ -z "${PROFILE_SUPPORTED_FAMILIES:-}" ]]`: if `[[ -n "${family}" ]]`, echo `"Error: --family is not supported for '${purpose}' (got '${family}')." >&2` and `exit 1`.
   - Else (`PROFILE_SUPPORTED_FAMILIES` is non-empty): set `family="${family:-${PROFILE_DEFAULT_FAMILY:-}}"`, and if `! profile_supports_family "${family}"`, echo `"Error: unsupported family '${family}' for '${purpose}'. Supported: ${PROFILE_SUPPORTED_FAMILIES// /, }." >&2` and `exit 1`.

In `lib/run-model-llama-dot-cpp.sh`:
- After `if [[ -n "${fit_mode}" ]]; then cmd_args+=(--fit "${fit_mode}"); fi`, add:
  ```bash
  if [[ -n "${override_tensor}" ]]; then
    cmd_args+=(--override-tensor "${override_tensor}");
  fi
  ```

- [ ] **Step 4: Run `tests/test_run_model.sh` to verify all tests pass**

Run: `bash tests/test_run_model.sh`
Expected: PASS (0 failed, including Tests `31a`–`31c` and all existing `1`–`30e` tests).

- [ ] **Step 5: Commit**

```bash
git add bin/run-model lib/run-model-llama-dot-cpp.sh tests/test_run_model.sh
git commit -m "feat(run-model): add --family validation and --override-tensor plumbing"
```

---

### Task 2: Add `deepseek` Family Support and Per-Family Quant Validation to `lib/models/high.sh`

**Files:**
- Modify: `lib/models/high.sh:1-78`
- Test: `tests/test_run_model.sh`

**Interfaces:**
- Consumes: `family`, `quantization`, `override_tensor`, `override_tensor_cli`, `reasoning`, `reasoning_effort`, `chat_template_kwargs`, `chat_template_kwargs_cli` from `bin/run-model`.
- Produces:
  - `PROFILE_SUPPORTED_FAMILIES="glm deepseek"` and `PROFILE_DEFAULT_FAMILY="glm"` in `lib/models/high.sh`.
  - `profile_resolve_gguf "<quant>"`: switches on `${family:-glm}` to resolve `unsloth/GLM-5.3-Flash-GGUF` (unchanged `2|3|4|5|6|8`) or `unsloth/DeepSeek-V4.1-Flash-1214-GGUF` (`2`→7 parts `UD-Q2_K_XL`, `3`→8 parts `UD-Q3_K_XL`, `4`→9 parts `UD-Q4_K_XL`, `8`→9 parts `Q8_0`, `mmproj-BF16.gguf`, and exit `1` on `5|6|*`).
  - `profile_apply_llama_defaults`: switches on `${family:-glm}` to apply GLM defaults (unchanged) or DeepSeek defaults (`temp=1.0`, `top_p=1.0`, `top_k=0`, `min_p=0.0`, `repeat_penalty=1.0`, `batch_size=2048`, `ubatch_size=512`, `cache_type_k=f16`, `cache_type_v=f16`, `lazy_mode=on`, `fit_mode=off`, `override_tensor=per_layer_token_embd.weight=CPU` when `override_tensor_cli != "true"`, `reasoning=on`, `speculative=false`, `spec_type=draft-mtp`, `draft_max=2`, `mmproj_required=true`, and DeepSeek `chat_template_kwargs` logic).

- [ ] **Step 1: Write the failing tests in `tests/test_run_model.sh`**

Append Tests `32a`–`32i` before the `=== Test Summary ===` block in `tests/test_run_model.sh`:

```bash
# Test 32a: high --family glm matches default high behavior
echo "Test 32a: bin/run-model high --family glm --dry-run";
set +e;
output=$("${RUN_MODEL}" high --family glm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "high --family glm --dry-run exits with code 0";
assert_contains "${output}" "GLM-5.3-Flash-UD-Q4_K_XL-00001-of-00006.gguf" "Selects GLM Q4 part 1";
assert_contains "${output}" "--lazy-mode off" "Keeps lazy-mode off for glm";
assert_not_contains "${output}" "--override-tensor" "Omits --override-tensor for glm";

# Test 32b: high --family deepseek defaults (-q 4, -c 65536)
echo "Test 32b: bin/run-model high --family deepseek --dry-run";
set +e;
output=$("${RUN_MODEL}" high --family deepseek --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "high --family deepseek --dry-run exits with code 0";
assert_contains "${output}" "unsloth/DeepSeek-V4.1-Flash-1214-GGUF/UD-Q4_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL-00001-of-00009.gguf" "Selects DeepSeek Q4_K_XL part 1 of 9";
assert_contains "${output}" "DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL.mmproj" "Uses per-tag self-contained mmproj";
assert_contains "${output}" "--alias jzaleski/high" "Uses alias jzaleski/high";
assert_contains "${output}" "--ctx-size 65536" "Uses default ctx-size 65536";
assert_contains "${output}" "--lazy-mode on" "Enables lazy-mode for Engram";
assert_contains "${output}" "--override-tensor per_layer_token_embd.weight=CPU" "Pins per_layer_token_embd.weight to CPU";
assert_contains "${output}" "--temp 1.0" "Uses temp 1.0";
assert_contains "${output}" "--top-p 1.0" "Uses top-p 1.0";
assert_contains "${output}" "--top-k 0" "Uses top-k 0";
assert_contains "${output}" "--min-p 0.0" "Uses min-p 0.0";
assert_contains "${output}" "--cache-type-k f16" "Uses f16 K cache";
assert_contains "${output}" "--cache-type-v f16" "Uses f16 V cache";
assert_contains "${output}" "--reasoning on" "Enables reasoning";
assert_contains "${output}" '--chat-template-kwargs {"reasoning_effort":75}' "Sets numeric reasoning_effort 75";
assert_not_contains "${output}" "--reasoning-effort" "Omits --reasoning-effort CLI flag by default on deepseek";
assert_not_contains "${output}" "--spec-type" "Omits --spec-type by default on deepseek";

# Test 32c: high --family deepseek quant mappings (-q 2, 3, 8) and FAMILY env + -c override
echo "Test 32c: high --family deepseek quant mappings and overrides";
set +e;
output=$("${RUN_MODEL}" high --family deepseek -q 2 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "deepseek -q 2 exits with code 0";
assert_contains "${output}" "UD-Q2_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q2_K_XL-00001-of-00007.gguf" "Maps -q 2 to 7-part UD-Q2_K_XL";

set +e;
output=$("${RUN_MODEL}" high --family deepseek -q 3 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "deepseek -q 3 exits with code 0";
assert_contains "${output}" "UD-Q3_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q3_K_XL-00001-of-00008.gguf" "Maps -q 3 to 8-part UD-Q3_K_XL";

set +e;
output=$(FAMILY=deepseek "${RUN_MODEL}" high -q 8 -c 131072 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "FAMILY=deepseek -q 8 -c 131072 exits with code 0";
assert_contains "${output}" "Q8_0/DeepSeek-V4.1-Flash-1214-Q8_0-00001-of-00009.gguf" "Maps -q 8 to 9-part Q8_0";
assert_contains "${output}" "DeepSeek-V4.1-Flash-1214-Q8_0.mmproj" "Uses Q8_0 mmproj for -q 8";
assert_contains "${output}" "--ctx-size 131072" "Overrides ctx-size to 131072";

# Test 32d: high --family deepseek rejects missing quantizations (5, 6) across --dry-run, --download-only, --cli
echo "Test 32d: high --family deepseek rejects missing quants 5 and 6";
for missing_q in 5 6; do
  set +e;
  output=$("${RUN_MODEL}" high --family deepseek -q "${missing_q}" --dry-run 2>&1);
  status=$?;
  set -e;
  assert_exit_code 1 "${status}" "Rejects deepseek -q ${missing_q} with exit code 1";
  assert_contains "${output}" "Supported: 2, 3, 4, 8" "Error lists supported deepseek quantizations for -q ${missing_q}";
done

set +e;
output=$("${RUN_MODEL}" high --family deepseek -q 6 --download-only --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects deepseek -q 6 --download-only --dry-run before printing downloads";
assert_not_contains "${output}" "bin/download-model" "Does not print download commands on invalid quant";

set +e;
output=$("${RUN_MODEL}" high --family deepseek -q 5 --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects deepseek -q 5 --cli --dry-run with exit code 1";

# Test 32e: high --family deepseek --download-only --dry-run
echo "Test 32e: bin/run-model high --family deepseek --download-only --dry-run";
set +e;
output=$("${RUN_MODEL}" high --family deepseek --download-only --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "deepseek --download-only --dry-run exits with code 0";
assert_contains "${output}" "DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL-00001-of-00009.gguf" "Includes shard 1 download";
assert_contains "${output}" "DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL-00009-of-00009.gguf" "Includes shard 9 download";
assert_contains "${output}" "mmproj-BF16.gguf" "Includes mmproj-BF16.gguf download";
assert_contains "${output}" "DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL.mmproj" "Saves mmproj under per-tag name";

# Test 32f: high --family deepseek reasoning variants (--no-reasoning, numeric/symbolic --reasoning-effort)
echo "Test 32f: high --family deepseek reasoning variants";
set +e;
output=$("${RUN_MODEL}" high --family deepseek --no-reasoning --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "deepseek --no-reasoning exits with code 0";
assert_contains "${output}" "--reasoning off" "Sets --reasoning off";
assert_contains "${output}" '--chat-template-kwargs {"enable_thinking":false}' "Disables thinking in template kwargs";

set +e;
output=$("${RUN_MODEL}" high --family deepseek --reasoning-effort 90 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "deepseek --reasoning-effort 90 exits with code 0";
assert_contains "${output}" '--chat-template-kwargs {"reasoning_effort":90}' "Passes numeric reasoning_effort 90 in template kwargs";
assert_not_contains "${output}" "--reasoning-effort 90" "Does not pass integer to llama-server --reasoning-effort";

set +e;
output=$("${RUN_MODEL}" high --family deepseek --reasoning-effort max --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "deepseek --reasoning-effort max exits with code 0";
assert_contains "${output}" "--reasoning-effort max" "Passes symbolic --reasoning-effort max to llama-server";
assert_contains "${output}" '--chat-template-kwargs {"reasoning_effort":"max"}' "Passes symbolic reasoning_effort in template kwargs";

# Test 32g: high --family deepseek --no-override-tensor and --override-tensor override
echo "Test 32g: high --family deepseek override-tensor controls";
set +e;
output=$("${RUN_MODEL}" high --family deepseek --no-override-tensor --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "deepseek --no-override-tensor exits with code 0";
assert_not_contains "${output}" "--override-tensor" "--no-override-tensor suppresses default CPU override";

set +e;
output=$("${RUN_MODEL}" high --family deepseek --override-tensor "custom.weight=CPU" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "deepseek --override-tensor override exits with code 0";
assert_contains "${output}" "--override-tensor custom.weight=CPU" "Overrides default tensor placement";

# Test 32h: high --family deepseek with custom local -m
echo "Test 32h: high --family deepseek with custom local -m";
tmp_ds_dir="$(mktemp -d)";
touch "${tmp_ds_dir}/custom-ds.gguf";
set +e;
output=$("${RUN_MODEL}" high --family deepseek -m "${tmp_ds_dir}/custom-ds.gguf" --dry-run 2>&1);
status=$?;
set -e;
rm -rf "${tmp_ds_dir}";
assert_exit_code 0 "${status}" "deepseek custom -m exits with code 0";
assert_contains "${output}" "--model ${tmp_ds_dir}/custom-ds.gguf" "Uses custom GGUF path";
assert_contains "${output}" "--lazy-mode on" "Applies DeepSeek lazy-mode default";
assert_contains "${output}" "--override-tensor per_layer_token_embd.weight=CPU" "Applies DeepSeek override-tensor default";
assert_not_contains "${output}" "--mmproj" "Omits --mmproj when custom -m has no sidecar mmproj";

# Test 32i: unknown family on high rejected
echo "Test 32i: unknown family rejected on high";
set +e;
output=$("${RUN_MODEL}" high --family unknown --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects unknown family on high with exit code 1";
assert_contains "${output}" "glm, deepseek" "Error lists supported high families";
```

- [ ] **Step 2: Run `tests/test_run_model.sh` to verify the new tests fail**

Run: `bash tests/test_run_model.sh`
Expected: FAIL on Tests `32a`–`32i` (`--family is not supported for 'high'`).

- [ ] **Step 3: Implement `deepseek` family support in `lib/models/high.sh`**

Update `lib/models/high.sh`:
1. Declare `PROFILE_SUPPORTED_FAMILIES="glm deepseek";` and `PROFILE_DEFAULT_FAMILY="glm";`.
2. In `profile_resolve_gguf()`:
   - Read `local active_family="${family:-${PROFILE_DEFAULT_FAMILY}}";`
   - Case `"${active_family}"`:
     - `glm`: keep exact existing `unsloth/GLM-5.3-Flash-GGUF` mapping (`2`:4, `3`:4, `4`:6, `5`:6, `6`:7, `8`:8 `Q8_0`).
     - `deepseek`: `hf_repo="unsloth/DeepSeek-V4.1-Flash-1214-GGUF"`, `mmproj_hf_filename="mmproj-BF16.gguf"`, `mtp_hf_filename=""`; map `2`→7 parts `UD-Q2_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q2_K_XL.gguf`, `3`→8 parts `UD-Q3_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q3_K_XL.gguf`, `4`→9 parts `UD-Q4_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL.gguf`, `8`→9 parts `Q8_0/DeepSeek-V4.1-Flash-1214-Q8_0.gguf`, and `5|6|*` → `echo "Error: unsupported quantization '${quant}' for high profile (family 'deepseek'). Supported: 2, 3, 4, 8." >&2; exit 1;`.
     - `*`: `echo "Error: unsupported family '${active_family}' for high profile." >&2; exit 1;`.
3. In `profile_apply_llama_defaults()`:
   - Keep `glm` branch identical to existing defaults.
   - Add `deepseek` branch setting:
     - `port="${port:-${PROFILE_DEFAULT_PORT}}"`
     - `temp="${temp:-1.0}"`, `top_p="${top_p:-1.0}"`, `top_k="${top_k:-0}"`, `min_p="${min_p:-0.0}"`, `repeat_penalty="${repeat_penalty:-1.0}"`
     - `batch_size="${batch_size:-2048}"`, `ubatch_size="${ubatch_size:-512}"`
     - `cache_type_k="${cache_type_k:-f16}"`, `cache_type_v="${cache_type_v:-f16}"`
     - `lazy_mode="${lazy_mode:-on}"`, `fit_mode="${fit_mode:-off}"`
     - `if [[ "${override_tensor_cli:-}" != "true" ]]; then override_tensor="${override_tensor:-per_layer_token_embd.weight=CPU}"; fi`
     - `reasoning="${reasoning:-on}"`, `speculative="${speculative:-false}"`, `spec_type="${spec_type:-draft-mtp}"`, `draft_max="${draft_max:-2}"`, `mmproj_required="${mmproj_required:-true}"`
     - Chat template kwargs when `chat_template_kwargs_cli != "true"` and `chat_template_kwargs` is empty:
       - If `[[ "${reasoning}" == "off" ]]`: `chat_template_kwargs='{"enable_thinking":false}'`
       - Elif `[[ -n "${reasoning_effort}" ]]`:
         - If `[[ "${reasoning_effort}" =~ ^[0-9]+$ ]]`: `chat_template_kwargs="{\"reasoning_effort\":${reasoning_effort}}"`; `reasoning_effort=""`
         - Else: `chat_template_kwargs="{\"reasoning_effort\":\"${reasoning_effort}\"}"`
       - Else: `chat_template_kwargs='{"reasoning_effort":75}'`

- [ ] **Step 4: Run `tests/test_run_model.sh` to verify all tests pass**

Run: `bash tests/test_run_model.sh`
Expected: PASS (0 failed across all tests including `32a`–`32i`).

- [ ] **Step 5: Commit**

```bash
git add lib/models/high.sh tests/test_run_model.sh
git commit -m "feat(models): add DeepSeek-V4.1-Flash-1214 family support to high tier"
```

---

### Task 3: Update Documentation (`README.md` and `AGENTS.md`)

**Files:**
- Modify: `README.md:10,247-263,279,288-358,385-430,739-755`
- Modify: `AGENTS.md:10,69,117-125,180-195,200-210,360-366`

**Interfaces:**
- Consumes: Final CLI flags (`--family`, `--override-tensor`, `--no-override-tensor`), env vars (`FAMILY`, `OVERRIDE_TENSOR`), and DeepSeek shard/flag defaults from Tasks 1–2.
- Produces: Up-to-date `README.md` and `AGENTS.md` matching all repo documentation rules (defaults, env vars, usage examples, model matrix, cache layout).

- [ ] **Step 1: Update `README.md` for `high` `--family` (`glm` / `deepseek`), `--override-tensor`, and `FAMILY`/`OVERRIDE_TENSOR` env vars**

Update these sections in `README.md`:
1. Overview (`~line 10`): note `high` supports `--family glm` (default: `GLM-5.3-Flash 320B-A18B`) and `--family deepseek` (`DeepSeek-V4.1-Flash-1214` via `unsloth/DeepSeek-V4.1-Flash-1214-GGUF`, Engram SSD `mmap` + `--lazy-mode on` + `--override-tensor per_layer_token_embd.weight=CPU`).
2. Environment Variables table (`~lines 247-263`): document `FAMILY` (default `glm` for `high`, unset elsewhere) and `OVERRIDE_TENSOR` (default `per_layer_token_embd.weight=CPU` for `high --family deepseek`, unset elsewhere).
3. `run-model` Purposes, CLI Options (`--family`, `--override-tensor`, `--no-override-tensor`), Model Mapping & Quantization Matrix (row for `high --family deepseek`: `-q 4` default, `2`:7 parts, `3`:8 parts, `4`:9 parts, `8`:`Q8_0` 9 parts, `5`/`6` rejected), Model Cache Layout (`unsloth/DeepSeek-V4.1-Flash-1214-GGUF/...`), Usage examples (`./bin/run-model high --family deepseek -q 8 -c 131072`), and Performance Tips (`high` DeepSeek tuning bullet).

- [ ] **Step 2: Update `AGENTS.md` to mirror `README.md`**

Update these sections in `AGENTS.md`:
1. Project Overview (`~line 10`) and Project Structure (`~line 69`, `high.sh` note).
2. Build/Test Commands examples (`./bin/run-model high --family deepseek -q 8 -c 131072`).
3. Environment Variables table (`FAMILY`, `OVERRIDE_TENSOR`).
4. Architecture diagram (`~line 203`) and Performance section (`~line 362`) noting both `high` families (`glm` default and `deepseek`).

- [ ] **Step 3: Verify documentation accuracy against CLI `--help` and tests**

Run: `bash tests/test_run_model.sh && ./bin/run-model --help | grep -E "family|override-tensor|high"`
Expected: `tests/test_run_model.sh` passes and documented flags/defaults match `--help` output verbatim.

- [ ] **Step 4: Commit**

```bash
git add README.md AGENTS.md
git commit -m "docs: document high-tier --family selector and DeepSeek-V4.1-Flash-1214"
```

---

## Parallel Dispatch Analysis

### Batch 1 (sequential foundation):
- **Task 1** (`bin/run-model`, `lib/run-model-llama-dot-cpp.sh`, `tests/test_run_model.sh`)
  Rationale: Establishes `--family` parsing/validation and `--override-tensor` plumbing required before `high.sh` and `tests/test_run_model.sh` DeepSeek tests can pass.

### Batch 2 (independent — dispatch together):
- **Task 2** (`lib/models/high.sh`, `tests/test_run_model.sh`) + **Task 3** (`README.md`, `AGENTS.md`)
  Rationale: Zero file overlap between source/tests (`lib/models/high.sh`, `tests/test_run_model.sh`) and documentation (`README.md`, `AGENTS.md`); Task 3 acts as a doc-worker alongside Task 2.
