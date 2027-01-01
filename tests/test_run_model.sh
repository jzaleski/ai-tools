#!/usr/bin/env bash

set -e;

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)";
RUN_MODEL="${REPO_ROOT}/bin/run-model";

PASSED=0;
FAILED=0;

assert_contains() {
  local output="${1}";
  local expected="${2}";
  local description="${3}";

  if echo "${output}" | grep -q -- "${expected}"; then
    echo "  [PASS] ${description}";
    PASSED=$((PASSED + 1));
  else
    echo "  [FAIL] ${description}";
    echo "         Expected to find: '${expected}'";
    echo "         In output: '${output}'";
    FAILED=$((FAILED + 1));
  fi
}

assert_not_contains() {
  local output="${1}";
  local unexpected="${2}";
  local description="${3}";

  if ! echo "${output}" | grep -q -- "${unexpected}"; then
    echo "  [PASS] ${description}";
    PASSED=$((PASSED + 1));
  else
    echo "  [FAIL] ${description}";
    echo "         Expected NOT to find: '${unexpected}'";
    echo "         In output: '${output}'";
    FAILED=$((FAILED + 1));
  fi
}

assert_exit_code() {
  local expected="${1}";
  local actual="${2}";
  local description="${3}";

  if [[ "${actual}" -eq "${expected}" ]]; then
    echo "  [PASS] ${description}";
    PASSED=$((PASSED + 1));
  else
    echo "  [FAIL] ${description} (expected ${expected}, got ${actual})";
    FAILED=$((FAILED + 1));
  fi
}

echo "=== Running bin/run-model CLI Test Harness ===";

# Test 1: text --dry-run
echo "Test 1: bin/run-model text --dry-run";
set +e;
output=$("${RUN_MODEL}" text --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "llama-server" "Contains llama-server";
assert_contains "${output}" "Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.gguf" "Selects Q4_K_XL Mistral model";
assert_contains "${output}" "jzaleski/text" "Uses alias jzaleski/text";
assert_contains "${output}" "8080" "Uses port 8080";
assert_contains "${output}" "65536" "Uses default ctx-size 65536";
assert_contains "${output}" "--n-gpu-layers -1" "Defaults n-gpu-layers to -1";
assert_contains "${output}" "2048" "Uses batch-size 2048";
assert_contains "${output}" "1024" "Uses ubatch-size 1024";
assert_contains "${output}" "mmap" "Uses mmap load-mode";
assert_contains "${output}" "--cache-ram 8192" "Uses 8192 cache-ram";
assert_contains "${output}" "--fit off" "Disables auto-fit heuristic";
assert_contains "${output}" "--spec-type ngram-mod" "Uses ngram-mod spec-type for text";
assert_not_contains "${output}" "--lazy-mode" "Text omits --lazy-mode by default";
assert_not_contains "${output}" "--presence-penalty" "Text omits --presence-penalty by default";
assert_not_contains "${output}" "--reasoning" "Text omits --reasoning by default";

# Test 2: text -q 6 --dry-run
echo "Test 2: bin/run-model text -q 6 --dry-run";
set +e;
output=$("${RUN_MODEL}" text -q 6 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "Mistral-Small-3.2-24B-Instruct-2506-UD-Q6_K_XL.gguf" "Selects Q6_K_XL Mistral model";

# Test 2b: text -q 5 --dry-run
echo "Test 2b: bin/run-model text -q 5 --dry-run";
set +e;
output=$("${RUN_MODEL}" text -q 5 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "Mistral-Small-3.2-24B-Instruct-2506-UD-Q5_K_XL.gguf" "Selects Q5_K_XL Mistral model";

# Test 2c: text -q 3 --dry-run
echo "Test 2c: bin/run-model text -q 3 --dry-run";
set +e;
output=$("${RUN_MODEL}" text -q 3 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "Mistral-Small-3.2-24B-Instruct-2506-UD-Q3_K_XL.gguf" "Selects Q3_K_XL Mistral model";

# Test 2d: text -q 2 --dry-run
echo "Test 2d: bin/run-model text -q 2 --dry-run";
set +e;
output=$("${RUN_MODEL}" text -q 2 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "Mistral-Small-3.2-24B-Instruct-2506-UD-Q2_K_XL.gguf" "Selects Q2_K_XL Mistral model";

# Test 3: text -q 8 --dry-run
echo "Test 3: bin/run-model text -q 8 --dry-run";
set +e;
output=$("${RUN_MODEL}" text -q 8 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "Mistral-Small-3.2-24B-Instruct-2506-UD-Q8_K_XL.gguf" "Selects Q8_K_XL Mistral model";

# Test 4: text -c 262144 --dry-run
echo "Test 4: bin/run-model text -c 262144 --dry-run";
set +e;
output=$("${RUN_MODEL}" text -c 262144 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--ctx-size 262144" "Overrides ctx-size to 262144";

# Test 4b: text ignores unrelated mmproj in same directory
echo "Test 4b: text ignores unrelated mmproj in same directory";
tmp_models="$(mktemp -d)";
mkdir -p "${tmp_models}/unsloth";
touch "${tmp_models}/unsloth/Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.gguf";
touch "${tmp_models}/unsloth/Qwen3.8-27B-UD-Q4_K_XL.mmproj";
set +e;
output=$(MODELS_DIR="${tmp_models}" "${RUN_MODEL}" text --dry-run 2>&1);
status=$?;
set -e;
rm -rf "${tmp_models}";
assert_exit_code 0 "${status}" "Exits with code 0";
assert_not_contains "${output}" "--mmproj" "Does not load unrelated mmproj from directory";

# Test 4c: text loads matching per-tag mmproj when present
echo "Test 4c: text loads matching per-tag mmproj when present";
tmp_models="$(mktemp -d)";
mkdir -p "${tmp_models}/unsloth";
touch "${tmp_models}/unsloth/Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.gguf";
touch "${tmp_models}/unsloth/Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.mmproj";
set +e;
output=$(MODELS_DIR="${tmp_models}" "${RUN_MODEL}" text --dry-run 2>&1);
status=$?;
set -e;
rm -rf "${tmp_models}";
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--mmproj" "Loads matching per-tag mmproj";
assert_contains "${output}" "Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.mmproj" "Specifies exact matching mmproj path";

# Test 5: medium --dry-run
echo "Test 5: bin/run-model medium --dry-run";
set +e;
output=$("${RUN_MODEL}" medium --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "llama-server" "Contains llama-server";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf" "Selects Qwen4-35B-A3B Q4 part 1";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q4_K_XL.mmproj" "Uses per-tag self-contained mmproj";
assert_contains "${output}" "jzaleski/medium" "Uses alias jzaleski/medium";
assert_contains "${output}" "8080" "Uses default port 8080";
assert_contains "${output}" "65536" "Uses default ctx-size 65536";
assert_contains "${output}" "--jinja" "Includes --jinja flag";
assert_contains "${output}" "mmap" "Uses mmap load-mode";
assert_contains "${output}" "--lazy-mode off" "Disables lazy mode";
assert_contains "${output}" "--ubatch-size 512" "Uses 512 ubatch-size";
assert_contains "${output}" "--cache-type-k f16" "Uses f16 K cache";
assert_contains "${output}" "--cache-type-v f16" "Uses f16 V cache";
assert_contains "${output}" "chat-template-kwargs" "Includes default reasoning chat-template-kwargs";
assert_contains "${output}" "--spec-type draft-mtp" "Includes draft-mtp spec-type";
assert_contains "${output}" "--reasoning on" "Enables reasoning";

# Test 6: medium -q 6 --dry-run
echo "Test 6: bin/run-model medium -q 6 --dry-run";
set +e;
output=$("${RUN_MODEL}" medium -q 6 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q6_K_XL-00001-of-00002.gguf" "Selects Qwen4-35B-A3B Q6 part 1";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q6_K_XL.mmproj" "Uses per-tag self-contained mmproj for Q6";

# Test 6b: medium -q 5 --dry-run
echo "Test 6b: bin/run-model medium -q 5 --dry-run";
set +e;
output=$("${RUN_MODEL}" medium -q 5 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q5_K_XL-00001-of-00002.gguf" "Selects Qwen4-35B-A3B Q5 part 1";

# Test 6c: medium -q 3 --dry-run
echo "Test 6c: bin/run-model medium -q 3 --dry-run";
set +e;
output=$("${RUN_MODEL}" medium -q 3 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q3_K_XL-00001-of-00002.gguf" "Selects Qwen4-35B-A3B Q3 part 1";

# Test 6d: medium -q 2 --dry-run
echo "Test 6d: bin/run-model medium -q 2 --dry-run";
set +e;
output=$("${RUN_MODEL}" medium -q 2 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q2_K_XL-00001-of-00002.gguf" "Selects Qwen4-35B-A3B Q2 part 1";

# Test 7: medium -q 8 --dry-run
echo "Test 7: bin/run-model medium -q 8 --dry-run";
set +e;
output=$("${RUN_MODEL}" medium -q 8 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q8_K_XL-00001-of-00002.gguf" "Selects Qwen4-35B-A3B Q8 part 1";

# Test 8: transcription --dry-run
echo "Test 8: bin/run-model transcription --dry-run";
set +e;
output=$("${RUN_MODEL}" transcription --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "lib/whisper_server.py" "Executes lib/whisper_server.py";
assert_contains "${output}" "8765" "Uses port 8765";
assert_contains "${output}" "--model turbo" "Uses default model turbo";

# Test 9: invalid_purpose exits with code 1
echo "Test 9: bin/run-model invalid_purpose";
set +e;
output=$("${RUN_MODEL}" invalid_purpose 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects invalid purpose with exit code 1";

# Test 10: default purpose omitted (defaults to text)
echo "Test 10: bin/run-model --dry-run (default text)";
set +e;
output=$("${RUN_MODEL}" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "jzaleski/text" "Defaults to jzaleski/text";
assert_contains "${output}" "Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.gguf" "Selects Q4 Mistral model";

# Test 11: unsupported quantization exits with code 1
echo "Test 11: bin/run-model text -q 7 --dry-run";
set +e;
output=$("${RUN_MODEL}" text -q 7 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects unsupported quantization with exit code 1";
assert_contains "${output}" "Must be 2, 3, 4, 5, 6, or 8" "Error message specifies supported quantizations";

# Test 12: speculative draft model flag propagates
echo "Test 12: bin/run-model text -md /path/to/draft.gguf --dry-run";
set +e;
output=$("${RUN_MODEL}" text -md /path/to/draft.gguf --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--spec-draft-model /path/to/draft.gguf" "Includes draft model path";
assert_contains "${output}" "--spec-type draft-simple" "Uses default draft-simple spec-type for text";
assert_contains "${output}" "--spec-draft-n-max 5" "Uses default draft-max 5";

# Test 13: --no-speculative disables draft model
echo "Test 13: bin/run-model text --no-speculative -md /path/to/draft.gguf --dry-run";
set +e;
output=$("${RUN_MODEL}" text --no-speculative -md /path/to/draft.gguf --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
if echo "${output}" | grep -q -- "--spec-draft-model"; then
  echo "  [FAIL] Expected --spec-draft-model to be omitted";
  FAILED=$((FAILED + 1));
else
  echo "  [PASS] Omits --spec-draft-model when --no-speculative";
  PASSED=$((PASSED + 1));
fi

# Test 13b: explicit --spec-type ngram-mod
echo "Test 13b: bin/run-model text --spec-type ngram-mod --dry-run";
set +e;
output=$("${RUN_MODEL}" text --spec-type ngram-mod --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--spec-type ngram-mod" "Includes explicit ngram-mod spec-type";
assert_contains "${output}" "--spec-ngram-mod-n-match 16" "Includes ngram-mod match parameter";

# Test 14: transcription custom model and device
echo "Test 14: bin/run-model transcription -m base --device cpu --dry-run";
set +e;
output=$("${RUN_MODEL}" transcription -m base --device cpu --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--model base" "Overrides model to base";
assert_contains "${output}" "--device cpu" "Overrides device to cpu";

# Test 15: host and port override
echo "Test 15: bin/run-model text -H 0.0.0.0 -p 9999 --dry-run";
set +e;
output=$("${RUN_MODEL}" text -H 0.0.0.0 -p 9999 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--host 0.0.0.0" "Overrides host to 0.0.0.0";
assert_contains "${output}" "--port 9999" "Overrides port to 9999";

# Test 16: extra args pass-through via --
echo "Test 16: bin/run-model text --dry-run -- --custom-flag custom-val";
set +e;
output=$("${RUN_MODEL}" text --dry-run -- --custom-flag custom-val 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--custom-flag custom-val" "Passes through extra args";

# Test 16b: metrics, slots, verbosity flags
echo "Test 16b: bin/run-model text --metrics --slots --verbosity 4 --dry-run";
set +e;
output=$("${RUN_MODEL}" text --metrics --slots --verbosity 4 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--metrics" "Includes --metrics flag when requested";
assert_contains "${output}" "--slots" "Includes --slots flag when requested";
assert_contains "${output}" "--verbosity 4" "Includes --verbosity 4 flag when requested";

# Test 17: explicit --purpose flag
echo "Test 17: bin/run-model --purpose medium --dry-run";
set +e;
output=$("${RUN_MODEL}" --purpose medium --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "jzaleski/medium" "Accepts --purpose medium";

# Test 18: shorthand --medium flag
echo "Test 18: bin/run-model --medium --dry-run";
set +e;
output=$("${RUN_MODEL}" --medium --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "jzaleski/medium" "Accepts shorthand --medium";

# Test 19: multimodal purpose is rejected
echo "Test 19: bin/run-model multimodal --dry-run";
set +e;
output=$("${RUN_MODEL}" multimodal --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects multimodal with exit code 1";

# Test 19b: removed multi / --multi purpose is rejected
echo "Test 19b: bin/run-model multi and --multi rejected";
set +e;
output=$("${RUN_MODEL}" multi --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects removed purpose multi with exit code 1";

set +e;
output=$("${RUN_MODEL}" --multi --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects removed flag --multi with exit code 1";

# Test 20: transcription -d cpu --dry-run
echo "Test 20: bin/run-model transcription -d cpu --dry-run";
set +e;
output=$("${RUN_MODEL}" transcription -d cpu --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--device cpu" "Overrides device to cpu with -d";

# Test 21: HOST=0.0.0.0 PORT=9100 MODEL=small DEVICE=cpu bin/run-model transcription --dry-run
echo "Test 21: HOST=0.0.0.0 PORT=9100 MODEL=small DEVICE=cpu bin/run-model transcription --dry-run";
set +e;
output=$(HOST=0.0.0.0 PORT=9100 MODEL=small DEVICE=cpu "${RUN_MODEL}" transcription --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--host 0.0.0.0" "Uses HOST";
assert_contains "${output}" "--port 9100" "Uses PORT";
assert_contains "${output}" "--model small" "Uses MODEL";
assert_contains "${output}" "--device cpu" "Uses DEVICE";

# Test 21b: PORT env-var with text model
echo "Test 21b: PORT=9200 bin/run-model text --dry-run";
set +e;
output=$(PORT=9200 "${RUN_MODEL}" text --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--port 9200" "Uses PORT with text";

# Test 21c: MODEL env-var with text model
echo "Test 21c: MODEL=/custom/model.gguf bin/run-model text --dry-run";
set +e;
output=$(MODEL="/custom/model.gguf" "${RUN_MODEL}" text --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--model /custom/model.gguf" "Uses MODEL with text";

# Test 22: HOST=0.0.0.0,:: run_model transcription --dry-run
echo "Test 22: HOST=0.0.0.0,:: bin/run-model transcription --dry-run";
set +e;
output=$(HOST="0.0.0.0,::" "${RUN_MODEL}" transcription --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--host 0.0.0.0,::" "Passes dual-stack 0.0.0.0,:: host via HOST env-var";

# Test 23: bin/run-model transcription -H 0.0.0.0,:: --dry-run
echo "Test 23: bin/run-model transcription -H 0.0.0.0,:: --dry-run";
set +e;
output=$("${RUN_MODEL}" transcription -H "0.0.0.0,::" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--host 0.0.0.0,::" "Overrides host to dual-stack 0.0.0.0,:: via -H flag";

# Test 24: text --cli --dry-run
echo "Test 24: bin/run-model text --cli --dry-run";
set +e;
output=$("${RUN_MODEL}" text --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "llama-cli" "Contains llama-cli";
assert_not_contains "${output}" "llama-server" "Does not contain llama-server";
assert_not_contains "${output}" "--alias" "Omits --alias in CLI mode";
assert_not_contains "${output}" "--host" "Omits --host in CLI mode";
assert_not_contains "${output}" "--port" "Omits --port in CLI mode";
assert_not_contains "${output}" "--metrics" "Omits --metrics in CLI mode";
assert_not_contains "${output}" "--slots" "Omits --slots in CLI mode";
assert_contains "${output}" "Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.gguf" "Selects Q4_K_XL Mistral model";
assert_contains "${output}" "--ctx-size 65536" "Includes context size";
assert_contains "${output}" "--spec-type ngram-mod" "Includes speculative decoding";

# Test 25: medium --cli --dry-run
echo "Test 25: bin/run-model medium --cli --dry-run";
set +e;
output=$("${RUN_MODEL}" medium --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "llama-cli" "Contains llama-cli";
assert_not_contains "${output}" "llama-server" "Does not contain llama-server";
assert_not_contains "${output}" "--alias" "Omits --alias in CLI mode";
assert_not_contains "${output}" "--host" "Omits --host in CLI mode";
assert_not_contains "${output}" "--port" "Omits --port in CLI mode";
assert_contains "${output}" "Qwen4-35B-A3B" "Selects Qwen4-35B-A3B";
assert_contains "${output}" "--mmproj" "Includes mmproj";
assert_contains "${output}" "--reasoning on" "Includes reasoning";
assert_contains "${output}" "--spec-type draft-mtp" "Includes draft-mtp";

# Test 26: transcription --cli --dry-run (rejected)
echo "Test 26: bin/run-model transcription --cli --dry-run";
set +e;
output=$("${RUN_MODEL}" transcription --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --cli for transcription with exit code 1";
assert_contains "${output}" "--cli is not supported for 'transcription'" "Error explains transcription incompatibility";

# Test 27: custom LLAMA_CLI binary override
echo "Test 27: LLAMA_CLI=/custom/path/llama-cli bin/run-model text --cli --dry-run";
set +e;
output=$(LLAMA_CLI="/custom/path/llama-cli" "${RUN_MODEL}" text --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "/custom/path/llama-cli" "Uses custom LLAMA_CLI binary";

# Test 28a: medium --download-only --dry-run
echo "Test 28a: bin/run-model medium --download-only --dry-run";
set +e;
output=$("${RUN_MODEL}" medium --download-only --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "bin/download-model" "Prints bin/download-model commands";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf" "Includes part 1 download";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf" "Includes part 2 download";
assert_contains "${output}" "mmproj-BF16.gguf" "Includes mmproj download";
assert_contains "${output}" "Qwen4-35B-A3B-UD-Q4_K_XL.mmproj" "Saves mmproj under per-tag name";
assert_not_contains "${output}" "llama-server" "Does not print llama-server in --download-only mode";

# Test 28b: custom local -m with --download-only fails fast
echo "Test 28b: bin/run-model text -m /tmp/custom.gguf --download-only";
set +e;
output=$("${RUN_MODEL}" text -m /tmp/custom.gguf --download-only 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects local -m with --download-only with exit code 1";
assert_contains "${output}" "--download-only" "Error mentions --download-only";

# Test 28c: text --download-only --dry-run and medium --download-only without llama-server
echo "Test 28c: llama.cpp --download-only execution without llama-server";
set +e;
output=$("${RUN_MODEL}" text --download-only --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "text --download-only --dry-run exits with code 0";
assert_contains "${output}" "bin/download-model" "text --download-only --dry-run prints bin/download-model";
assert_contains "${output}" "Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.gguf" "text --download-only --dry-run targets Mistral Q4";

tmp_dl_models="$(mktemp -d)";
mkdir -p "${tmp_dl_models}/unsloth/Qwen4-35B-A3B-GGUF/UD-Q4_K_XL";
touch "${tmp_dl_models}/unsloth/Qwen4-35B-A3B-GGUF/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf";
touch "${tmp_dl_models}/unsloth/Qwen4-35B-A3B-GGUF/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf";
touch "${tmp_dl_models}/unsloth/Qwen4-35B-A3B-GGUF/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL.mmproj";
set +e;
output=$(MODELS_DIR="${tmp_dl_models}" LLAMA_SERVER="/nonexistent/llama-server" "${RUN_MODEL}" medium --download-only 2>&1);
status=$?;
set -e;
rm -rf "${tmp_dl_models}";
assert_exit_code 0 "${status}" "medium --download-only succeeds when files exist even without llama-server";

# Test 28d: medium --no-reasoning --dry-run omits reasoning_effort kwargs
echo "Test 28d: bin/run-model medium --no-reasoning --dry-run";
set +e;
output=$("${RUN_MODEL}" medium --no-reasoning --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--reasoning off" "Sets --reasoning off";
assert_not_contains "${output}" "chat-template-kwargs" "Omits reasoning_effort kwargs when --no-reasoning";
assert_not_contains "${output}" "--reasoning-effort" "Omits --reasoning-effort when --no-reasoning";

# Test 28e: medium custom local -m sidecar mmproj behavior and ~ expansion on -md
echo "Test 28e: bin/run-model medium custom -m sidecar mmproj and -md tilde expansion";
tmp_custom_dir="$(mktemp -d)";
touch "${tmp_custom_dir}/custom.gguf";
set +e;
output=$("${RUN_MODEL}" medium -m "${tmp_custom_dir}/custom.gguf" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Custom -m without sidecar mmproj exits with code 0";
assert_not_contains "${output}" "--mmproj" "Omits --mmproj when custom -m has no sidecar mmproj";

touch "${tmp_custom_dir}/custom.mmproj";
set +e;
output=$("${RUN_MODEL}" medium -m "${tmp_custom_dir}/custom.gguf" --dry-run 2>&1);
status=$?;
set -e;
rm -rf "${tmp_custom_dir}";
assert_exit_code 0 "${status}" "Custom -m with sidecar mmproj exits with code 0";
assert_contains "${output}" "--mmproj ${tmp_custom_dir}/custom.mmproj" "Includes --mmproj when sidecar mmproj exists";

set +e;
output=$(HOME="/tmp/opencode/fake-home" "${RUN_MODEL}" medium -md "~/my-mtp.gguf" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "medium -md ~/my-mtp.gguf exits with code 0";
assert_contains "${output}" "--spec-draft-model /tmp/opencode/fake-home/my-mtp.gguf" "Expands tilde in draft_model path";

# Test 29a: low --dry-run
echo "Test 29a: bin/run-model low --dry-run";
set +e;
output=$("${RUN_MODEL}" low --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "llama-server" "Contains llama-server";
assert_contains "${output}" "unsloth/gemma-4-26B-A4B-it-GGUF/gemma-4-26B-A4B-it-UD-Q4_K_XL.gguf" "Selects Gemma 4 26B-A4B Q4_K_XL model";
assert_contains "${output}" "gemma-4-26B-A4B-it-UD-Q4_K_XL.mmproj" "Uses per-tag self-contained mmproj";
assert_contains "${output}" "--alias jzaleski/low" "Uses alias jzaleski/low";
assert_contains "${output}" "--port 8080" "Uses default port 8080";
assert_contains "${output}" "--ctx-size 65536" "Uses default ctx-size 65536";
assert_contains "${output}" "--cache-type-k q8_0" "Uses q8_0 K cache";
assert_contains "${output}" "--cache-type-v q8_0" "Uses q8_0 V cache";
assert_contains "${output}" "--temp 1.0" "Uses temp 1.0";
assert_contains "${output}" "--top-p 0.95" "Uses top-p 0.95";
assert_contains "${output}" "--top-k 64" "Uses top-k 64";
assert_contains "${output}" "--reasoning off" "Defaults reasoning off";
assert_contains "${output}" '--chat-template-kwargs {"enable_thinking":false}' "Defaults enable_thinking to false";
assert_not_contains "${output}" "--spec-type" "Omits --spec-type by default";

# Test 29b: low -q 6 -c 32768 --reasoning on --dry-run
echo "Test 29b: bin/run-model low -q 6 -c 32768 --reasoning on --dry-run";
set +e;
output=$("${RUN_MODEL}" low -q 6 -c 32768 --reasoning on --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "gemma-4-26B-A4B-it-UD-Q6_K_XL.gguf" "Selects Gemma 4 Q6_K_XL model";
assert_contains "${output}" "--ctx-size 32768" "Overrides ctx-size to 32768";
assert_contains "${output}" "--reasoning on" "Enables reasoning";
assert_contains "${output}" '--chat-template-kwargs {"enable_thinking":true}' "Sets enable_thinking to true";

# Test 29c: low explicit --chat-template-kwargs is not overwritten
echo "Test 29c: bin/run-model low --reasoning on --chat-template-kwargs '{\"custom\":true}' --dry-run";
set +e;
output=$("${RUN_MODEL}" low --reasoning on --chat-template-kwargs '{"custom":true}' --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" '--chat-template-kwargs {"custom":true}' "Preserves explicit --chat-template-kwargs";
assert_not_contains "${output}" "enable_thinking" "Does not overwrite explicit --chat-template-kwargs";

# Test 29d: --low -q 5 --dry-run and low --download-only --dry-run
echo "Test 29d: bin/run-model --low -q 5 --dry-run and low --download-only --dry-run";
set +e;
output=$("${RUN_MODEL}" --low -q 5 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--low -q 5 --dry-run exits with code 0";
assert_contains "${output}" "gemma-4-26B-A4B-it-UD-Q5_K_XL.gguf" "Selects Q5_K_XL Gemma 4 model via --low";
assert_contains "${output}" "gemma-4-26B-A4B-it-UD-Q5_K_XL.mmproj" "Selects Q5_K_XL mmproj via --low";
assert_contains "${output}" "--alias jzaleski/low" "Uses alias jzaleski/low";

set +e;
output=$("${RUN_MODEL}" low --download-only --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "low --download-only --dry-run exits with code 0";
assert_contains "${output}" "bin/download-model" "Prints bin/download-model commands";
assert_contains "${output}" "gemma-4-26B-A4B-it-UD-Q4_K_XL.gguf" "Includes single-file Q4_K_XL download";
assert_contains "${output}" "mmproj-BF16.gguf" "Includes mmproj-BF16.gguf download";
assert_not_contains "${output}" "00001-of-" "Does not use split shard suffix for single-file model";
assert_not_contains "${output}" "llama-server" "Does not print llama-server in --download-only mode";

set +e;
output=$("${RUN_MODEL}" --low -q 5 --download-only --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--low -q 5 --download-only --dry-run exits with code 0";
assert_contains "${output}" "gemma-4-26B-A4B-it-UD-Q5_K_XL.gguf" "Includes single-file Q5_K_XL download";
assert_contains "${output}" "mmproj-BF16.gguf" "Includes mmproj-BF16.gguf download for Q5";

# Test 29e: low --vllm --dry-run (supported on Linux/CUDA, rejected on Darwin)
echo "Test 29e: bin/run-model low --vllm --dry-run";
set +e;
output=$(VLLM_UNAME_S="Linux" "${RUN_MODEL}" low --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Allows --vllm for low on Linux with exit code 0";
assert_contains "${output}" "unsloth/gemma-4-26B-A4B-it-NVFP4" "Selects NVFP4 model for low --vllm";
assert_contains "${output}" "--served-model-name jzaleski/low" "Uses jzaleski/low alias for low --vllm";
assert_contains "${output}" "--tool-call-parser gemma4" "Uses gemma4 tool-call parser";
assert_contains "${output}" "--reasoning-parser gemma4" "Uses gemma4 reasoning parser";
set +e;
output=$(VLLM_UNAME_S="Darwin" "${RUN_MODEL}" low --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --vllm for low on Darwin with exit code 1";

# Test 29f: --parallel and --workers flags
echo "Test 29f: bin/run-model --parallel and --workers flags";
set +e;
output=$("${RUN_MODEL}" low --parallel 4 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Accepts --parallel 4 with exit code 0";
assert_contains "${output}" "--parallel 4" "Emits --parallel 4 to llama-server";
set +e;
output=$("${RUN_MODEL}" transcription --workers 4 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Accepts --workers 4 for transcription with exit code 0";
assert_contains "${output}" "--workers 4" "Emits --workers 4 to whisper_server.py";

# Test 30a: high --dry-run
echo "Test 30a: bin/run-model high --dry-run";
set +e;
output=$("${RUN_MODEL}" high --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "llama-server" "Contains llama-server";
assert_contains "${output}" "unsloth/GLM-5.3-Flash-GGUF/UD-Q4_K_XL/GLM-5.3-Flash-UD-Q4_K_XL-00001-of-00006.gguf" "Selects GLM-5.3-Flash Q4_K_XL part 1";
assert_contains "${output}" "GLM-5.3-Flash-UD-Q4_K_XL.mmproj" "Uses per-tag self-contained mmproj";
assert_contains "${output}" "--alias jzaleski/high" "Uses alias jzaleski/high";
assert_contains "${output}" "--port 8080" "Uses default port 8080";
assert_contains "${output}" "--ctx-size 65536" "Uses default ctx-size 65536";
assert_contains "${output}" "--threads 24" "Uses 24 threads by default for high";
assert_contains "${output}" "--ubatch-size 2048" "Uses 2048 ubatch-size by default for high";
assert_contains "${output}" "--cache-type-k f16" "Uses f16 K cache";
assert_contains "${output}" "--cache-type-v f16" "Uses f16 V cache";
assert_contains "${output}" "--temp 1.0" "Uses temp 1.0";
assert_contains "${output}" "--top-p 0.95" "Uses top-p 0.95";
assert_contains "${output}" "--reasoning on" "Enables reasoning";
assert_contains "${output}" "--reasoning-effort high" "Sets reasoning-effort high";
assert_contains "${output}" '--chat-template-kwargs {"reasoning_effort":"high"}' "Sets reasoning_effort kwargs";
assert_contains "${output}" "--spec-type draft-mtp" "Enables draft-mtp speculative decoding by default for glm";
assert_contains "${output}" "--spec-draft-n-max 2" "Sets spec-draft-n-max to 2 by default for glm";

# Test 30b: high quantization shard mapping (-q 2, 3, 5, 6, 8)
echo "Test 30b: bin/run-model high quantization shard mapping";
set +e;
output=$("${RUN_MODEL}" high -q 2 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "high -q 2 --dry-run exits with code 0";
assert_contains "${output}" "UD-Q2_K_XL/GLM-5.3-Flash-UD-Q2_K_XL-00001-of-00004.gguf" "Maps -q 2 to 4-part UD-Q2_K_XL";

set +e;
output=$("${RUN_MODEL}" high -q 3 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "high -q 3 --dry-run exits with code 0";
assert_contains "${output}" "UD-Q3_K_XL/GLM-5.3-Flash-UD-Q3_K_XL-00001-of-00004.gguf" "Maps -q 3 to 4-part UD-Q3_K_XL";

set +e;
output=$("${RUN_MODEL}" high -q 5 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "high -q 5 --dry-run exits with code 0";
assert_contains "${output}" "UD-Q5_K_XL/GLM-5.3-Flash-UD-Q5_K_XL-00001-of-00006.gguf" "Maps -q 5 to 6-part UD-Q5_K_XL";

set +e;
output=$("${RUN_MODEL}" high -q 6 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "high -q 6 --dry-run exits with code 0";
assert_contains "${output}" "UD-Q6_K_XL/GLM-5.3-Flash-UD-Q6_K_XL-00001-of-00007.gguf" "Maps -q 6 to 7-part UD-Q6_K_XL";

set +e;
output=$("${RUN_MODEL}" high -q 8 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "high -q 8 --dry-run exits with code 0";
assert_contains "${output}" "Q8_0/GLM-5.3-Flash-Q8_0-00001-of-00008.gguf" "Maps -q 8 to 8-part Q8_0";
assert_contains "${output}" "GLM-5.3-Flash-Q8_0.mmproj" "Uses GLM-5.3-Flash-Q8_0.mmproj for -q 8";

# Test 30c: high --download-only --dry-run
echo "Test 30c: bin/run-model high --download-only --dry-run";
set +e;
output=$("${RUN_MODEL}" high --download-only --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "high --download-only --dry-run exits with code 0";
assert_contains "${output}" "bin/download-model" "Prints bin/download-model commands";
assert_contains "${output}" "GLM-5.3-Flash-UD-Q4_K_XL-00001-of-00006.gguf" "Includes part 1 download";
assert_contains "${output}" "GLM-5.3-Flash-UD-Q4_K_XL-00002-of-00006.gguf" "Includes part 2 download";
assert_contains "${output}" "GLM-5.3-Flash-UD-Q4_K_XL-00003-of-00006.gguf" "Includes part 3 download";
assert_contains "${output}" "GLM-5.3-Flash-UD-Q4_K_XL-00004-of-00006.gguf" "Includes part 4 download";
assert_contains "${output}" "GLM-5.3-Flash-UD-Q4_K_XL-00005-of-00006.gguf" "Includes part 5 download";
assert_contains "${output}" "GLM-5.3-Flash-UD-Q4_K_XL-00006-of-00006.gguf" "Includes part 6 download";
assert_contains "${output}" "mmproj-BF16.gguf" "Includes mmproj-BF16.gguf download";
assert_contains "${output}" "GLM-5.3-Flash-UD-Q4_K_XL.mmproj" "Saves mmproj under per-tag name";
assert_not_contains "${output}" "llama-server" "Does not print llama-server in --download-only mode";

# Test 30d: --high --no-speculative --no-reasoning -t 8 --dry-run
echo "Test 30d: bin/run-model --high --no-speculative --no-reasoning -t 8 --dry-run";
set +e;
output=$("${RUN_MODEL}" --high --no-speculative --no-reasoning -t 8 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_not_contains "${output}" "--spec-type" "Omits --spec-type when --no-speculative";
assert_contains "${output}" "--threads 8" "Allows -t 8 override on high";
assert_contains "${output}" "--reasoning off" "Disables reasoning";
assert_not_contains "${output}" "reasoning_effort" "Omits reasoning_effort when --no-reasoning";

# Test 30e: high --vllm --dry-run rejected
echo "Test 30e: bin/run-model high --vllm --dry-run";
set +e;
output=$("${RUN_MODEL}" high --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --vllm for high with exit code 1";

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
output=$(OVERRIDE_TENSOR="blk.0.ffn=CPU" "${RUN_MODEL}" text --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "text with OVERRIDE_TENSOR env var exits with code 0";
assert_contains "${output}" "--override-tensor blk.0.ffn=CPU" "Emits OVERRIDE_TENSOR env var";

set +e;
output=$("${RUN_MODEL}" text --override-tensor=blk.1.ffn=CPU --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "text --override-tensor= exits with code 0";
assert_contains "${output}" "--override-tensor blk.1.ffn=CPU" "Emits --override-tensor= value";

set +e;
output=$(OVERRIDE_TENSOR="blk.0.ffn=CPU" "${RUN_MODEL}" text --no-override-tensor --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "text --no-override-tensor --dry-run exits with code 0";
assert_not_contains "${output}" "--override-tensor" "--no-override-tensor suppresses OVERRIDE_TENSOR";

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
assert_contains "${output}" "--threads 24" "Uses 24 threads by default for deepseek";
assert_contains "${output}" "--ubatch-size 2048" "Uses 2048 ubatch-size by default for deepseek";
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

set +e;
output=$("${RUN_MODEL}" high --family deepseek --reasoning-effort 90 --chat-template-kwargs '{"custom":true}' --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "deepseek --reasoning-effort 90 with explicit --chat-template-kwargs exits with code 0";
assert_contains "${output}" '--chat-template-kwargs {"custom":true}' "Preserves explicit --chat-template-kwargs";
assert_not_contains "${output}" "--reasoning-effort" "Does not pass numeric --reasoning-effort to llama-server when --chat-template-kwargs is explicit";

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

# Test 33: --omlx flag validation (--vllm, --cli, --thinking-budget, unsupported tier)
echo "Test 33: --omlx flag validation (--vllm, --cli, --thinking-budget, unsupported tier)";
set +e;
output=$("${RUN_MODEL}" medium --omlx --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --omlx --vllm with exit code 1";

set +e;
output=$("${RUN_MODEL}" medium --omlx --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --omlx --cli with exit code 1";

set +e;
output=$("${RUN_MODEL}" text --omlx --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects text --omlx with exit code 1";

set +e;
output=$("${RUN_MODEL}" medium --thinking-budget abc --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects non-integer --thinking-budget with exit code 1";

# Test 34: missing llama-server remediation mentions EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp
echo "Test 34: missing llama-server remediation mentions EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp";
tmp_missing_llama="$(mktemp -d)";
mkdir -p "${tmp_missing_llama}/unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF/UD-Q4_K_XL";
touch "${tmp_missing_llama}/unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF/UD-Q4_K_XL/Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.gguf";
set +e;
output=$(MODELS_DIR="${tmp_missing_llama}" LLAMA_SERVER="/nonexistent/llama-server" "${RUN_MODEL}" text 2>&1);
status=$?;
set -e;
rm -rf "${tmp_missing_llama}";
assert_exit_code 1 "${status}" "Missing llama-server exits with code 1";
assert_contains "${output}" "EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp" "Missing llama-server directs to EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp";

# Test 35: llama-server disables web UI (--no-webui) by default with --webui / LLAMA_WEBUI opt-in
echo "Test 35: llama-server --no-webui default and --webui / LLAMA_WEBUI opt-in";
for tier in text medium low high; do
  set +e;
  output=$("${RUN_MODEL}" "${tier}" --dry-run 2>&1);
  status=$?;
  set -e;
  assert_exit_code 0 "${status}" "${tier} --dry-run exits with code 0";
  assert_contains "${output}" "--no-webui" "${tier} emits --no-webui by default";
done

set +e;
output=$("${RUN_MODEL}" text --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "text --cli --dry-run exits with code 0";
assert_not_contains "${output}" "--no-webui" "text --cli omits --no-webui";
assert_not_contains "${output}" "--webui" "text --cli omits --webui";

set +e;
output=$("${RUN_MODEL}" text --webui --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "text --webui --dry-run exits with code 0";
assert_not_contains "${output}" "--no-webui" "text --webui omits --no-webui";
assert_contains "${output}" "--webui" "text --webui emits --webui";

set +e;
output=$(LLAMA_WEBUI=true "${RUN_MODEL}" medium --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "LLAMA_WEBUI=true medium --dry-run exits with code 0";
assert_not_contains "${output}" "--no-webui" "LLAMA_WEBUI=true omits --no-webui";
assert_contains "${output}" "--webui" "LLAMA_WEBUI=true emits --webui";

set +e;
output=$(LLAMA_WEBUI=true "${RUN_MODEL}" medium --no-webui --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "LLAMA_WEBUI=true --no-webui --dry-run exits with code 0";
assert_contains "${output}" "--no-webui" "--no-webui overrides LLAMA_WEBUI=true";

set +e;
output=$("${RUN_MODEL}" text --dry-run -- --webui 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "text --dry-run -- --webui exits with code 0";
assert_not_contains "${output}" "--no-webui" "Passthrough -- --webui suppresses --no-webui";

# Test 36: explicit --llama-cpp (and --llama.cpp alias) backend flag
echo "Test 36: explicit --llama-cpp backend flag";
set +e;
output=$("${RUN_MODEL}" --help 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--help exits with code 0";
assert_contains "${output}" "--llama-cpp" "--help documents --llama-cpp";

for tier in text medium low high; do
  set +e;
  output=$("${RUN_MODEL}" "${tier}" --llama-cpp --dry-run 2>&1);
  status=$?;
  set -e;
  assert_exit_code 0 "${status}" "${tier} --llama-cpp --dry-run exits with code 0";
  assert_contains "${output}" "llama-server" "${tier} --llama-cpp selects llama-server";
done

set +e;
output=$("${RUN_MODEL}" medium --llama.cpp --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "medium --llama.cpp alias --dry-run exits with code 0";
assert_contains "${output}" "llama-server" "medium --llama.cpp alias selects llama-server";

set +e;
output=$("${RUN_MODEL}" text --llama-cpp --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "text --llama-cpp --cli --dry-run exits with code 0";
assert_contains "${output}" "llama-cli" "text --llama-cpp --cli selects llama-cli";

set +e;
output=$("${RUN_MODEL}" medium --llama-cpp --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --llama-cpp --vllm with exit code 1";
assert_contains "${output}" "--llama-cpp cannot be combined with --vllm" "Error explains --llama-cpp --vllm conflict";

set +e;
output=$("${RUN_MODEL}" medium --llama-cpp --omlx --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --llama-cpp --omlx with exit code 1";
assert_contains "${output}" "--llama-cpp cannot be combined with --omlx" "Error explains --llama-cpp --omlx conflict";

set +e;
output=$("${RUN_MODEL}" transcription --llama-cpp --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects transcription --llama-cpp with exit code 1";
assert_contains "${output}" "--llama-cpp is not supported for 'transcription'" "Error explains --llama-cpp unsupported for transcription";

# --- Test 37: --gpus / GPUS multi-GPU selection & ordering (hermetic via NVIDIA_SMI override) ---
tmp_smi="$(mktemp)";
cat > "${tmp_smi}" <<'SMI_EOF'
#!/usr/bin/env bash
echo "0, NVIDIA GeForce RTX 2080 Ti, GPU-638f82cf-394c-055f-d613-331d9f914372"
echo "1, NVIDIA GeForce RTX 5080, GPU-7a416609-4825-25da-81dd-f56397c9c20b"
echo "2, NVIDIA GeForce RTX 3090, GPU-99999999-1111-2222-3333-444444444444"
SMI_EOF
chmod +x "${tmp_smi}";

UUID_2080="GPU-638f82cf-394c-055f-d613-331d9f914372";
UUID_5080="GPU-7a416609-4825-25da-81dd-f56397c9c20b";
UUID_3090="GPU-99999999-1111-2222-3333-444444444444";

# Test 37a: single GPU by index restricts CUDA_VISIBLE_DEVICES to only that GPU
echo "Test 37a: bin/run-model text --gpus 1 --dry-run";
set +e;
output=$(NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --gpus 1 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "llama-server" "Still builds the llama-server command";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_5080}'" "Restricts CUDA_VISIBLE_DEVICES to only GPU 1 (RTX 5080)";

# Test 37b: multi-GPU ordered list puts first as primary and excludes unlisted GPUs
echo "Test 37b: bin/run-model text --gpus 1,0 --dry-run";
set +e;
output=$(NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --gpus 1,0 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_5080},${UUID_2080}'" "Orders GPU 1 primary, GPU 0 secondary";
assert_not_contains "${output}" "${UUID_3090}" "Excludes unlisted GPU 2";

# Test 37c: name substrings with spaces around commas (case-insensitive)
echo "Test 37c: bin/run-model text --gpus 'rtx 5080, rtx 2080 ti' --dry-run";
set +e;
output=$(NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --gpus "rtx 5080, rtx 2080 ti" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_5080},${UUID_2080}'" "Matches trimmed name substrings case-insensitively";

# Test 37d: mixed UUID and index spec (-g short flag)
echo "Test 37d: bin/run-model text -g 'gpu-99999999-...,0' --dry-run";
set +e;
output=$(NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text -g "gpu-99999999-1111-2222-3333-444444444444,0" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_3090},${UUID_2080}'" "Matches mixed UUID (case-insensitive) and index";

# Test 37e: GPUS env var honored and CLI overrides GPUS
echo "Test 37e: GPUS env var and CLI override";
set +e;
output=$(GPUS="2,1" NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "GPUS env var exits with code 0";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_3090},${UUID_5080}'" "GPUS env var selects and orders GPUs";

set +e;
output=$(GPUS="2,1" NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --gpus=0 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--gpus=0 overrides GPUS env var";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_2080}'" "CLI --gpus overrides GPUS env var";

# Test 37f: --gpus all leaves CUDA_VISIBLE_DEVICES untouched
echo "Test 37f: --gpus all leaves CUDA_VISIBLE_DEVICES untouched";
set +e;
output=$(GPUS="1" "${RUN_MODEL}" text --gpus all --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--gpus all exits with code 0";
assert_not_contains "${output}" "CUDA_VISIBLE_DEVICES" "--gpus all clears GPUS pinning";

# Test 37g: ambiguous name spec is rejected
echo "Test 37g: bin/run-model text --gpus RTX --dry-run";
set +e;
output=$(NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --gpus "RTX" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects ambiguous spec with exit code 1";
assert_contains "${output}" "matches multiple GPUs" "Error explains ambiguity";

# Test 37h: unknown index and unknown UUID are rejected
echo "Test 37h: unknown index and unknown UUID rejected";
set +e;
output=$(NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --gpus 1,99 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects unknown index in list with exit code 1";
assert_contains "${output}" "does not match any GPU" "Error explains no match";

set +e;
output=$(NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --gpus "GPU-00000000-0000-0000-0000-000000000000" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects unknown UUID with exit code 1";
assert_contains "${output}" "does not match any GPU" "Error explains no match for UUID";

# Test 37i: duplicate GPU selection is rejected
echo "Test 37i: duplicate GPU selection rejected";
set +e;
output=$(NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --gpus "rtx 5080,1" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects duplicate GPU selection with exit code 1";
assert_contains "${output}" "more than once" "Error explains duplicate GPU";

# Test 37j: empty element in comma-separated list is rejected
echo "Test 37j: empty element in --gpus list rejected";
for bad_spec in "1," ",0" "1,,0" ","; do
  set +e;
  output=$(NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --gpus "${bad_spec}" --dry-run 2>&1);
  status=$?;
  set -e;
  assert_exit_code 1 "${status}" "Rejects '${bad_spec}' with exit code 1";
  assert_contains "${output}" "empty GPU specification" "Error explains empty GPU spec for '${bad_spec}'";
done

# Test 37k: conflict with pre-set CUDA_VISIBLE_DEVICES is rejected
echo "Test 37k: CUDA_VISIBLE_DEVICES=... GPUS=1 bin/run-model text --dry-run";
set +e;
output=$(CUDA_VISIBLE_DEVICES="GPU-anything" GPUS="1" NVIDIA_SMI="${tmp_smi}" "${RUN_MODEL}" text --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects conflicting CUDA_VISIBLE_DEVICES with exit code 1";
assert_contains "${output}" "cannot be combined" "Error explains the conflict";

# Test 37l: missing nvidia-smi is rejected when GPUs are requested
echo "Test 37l: NVIDIA_SMI=/nonexistent GPUS=1 bin/run-model text --dry-run";
set +e;
output=$(NVIDIA_SMI="/nonexistent/nvidia-smi" GPUS="1" "${RUN_MODEL}" text --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects missing nvidia-smi with exit code 1";
assert_contains "${output}" "nvidia-smi not found" "Error explains missing nvidia-smi";

# Test 37m: backward compat - no GPUS means no CUDA_VISIBLE_DEVICES pinning
echo "Test 37m: bin/run-model text --dry-run without GPUS";
set +e;
output=$("${RUN_MODEL}" text --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_not_contains "${output}" "CUDA_VISIBLE_DEVICES" "Leaves CUDA_VISIBLE_DEVICES untouched by default";

rm -f "${tmp_smi}";

# Test 38: --fit / FIT flag and passthrough deduplication for --parallel and --fit
echo "Test 38: --fit / FIT and passthrough deduplication for --parallel / --fit";
set +e;
output=$("${RUN_MODEL}" text --fit on --parallel 4 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--fit on --parallel 4 exits with code 0";
assert_contains "${output}" "--fit on" "Emits --fit on";
assert_not_contains "${output}" "--fit off" "Does not emit duplicate --fit off";
assert_contains "${output}" "--parallel 4" "Emits --parallel 4";
assert_not_contains "${output}" "--parallel 1" "Does not emit duplicate --parallel 1";

set +e;
output=$(FIT="on" "${RUN_MODEL}" text --no-fit --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "FIT=on --no-fit exits with code 0";
assert_contains "${output}" "--fit off" "--no-fit overrides FIT=on";
assert_not_contains "${output}" "--fit on" "Does not emit --fit on when overridden";

set +e;
output=$("${RUN_MODEL}" --fit text --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Bare --fit followed by positional purpose exits with code 0";
assert_contains "${output}" "--fit on" "Bare --fit enables --fit on";

set +e;
output=$("${RUN_MODEL}" text --fit=invalid --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects invalid --fit=invalid with exit code 1";
assert_contains "${output}" "--fit must be 'on' or 'off'" "Error explains valid --fit values";

set +e;
output=$("${RUN_MODEL}" text --dry-run -- --parallel 4 --fit on 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Passthrough -- --parallel 4 --fit on exits with code 0";
assert_contains "${output}" "--parallel 4" "Preserves passthrough --parallel 4";
assert_not_contains "${output}" "--parallel 1" "Suppresses default --parallel 1 when passed after --";
assert_contains "${output}" "--fit on" "Preserves passthrough --fit on";
assert_not_contains "${output}" "--fit off" "Suppresses default --fit off when passed after --";

# --- Test 39: transcription --gpus / GPUS CUDA selection (hermetic via NVIDIA_SMI override) ---
tmp_whisper_smi="$(mktemp)";
cat > "${tmp_whisper_smi}" <<'SMI_EOF'
#!/usr/bin/env bash
echo "0, NVIDIA GeForce RTX 2080 Ti, GPU-638f82cf-394c-055f-d613-331d9f914372"
echo "1, NVIDIA GeForce RTX 5080, GPU-7a416609-4825-25da-81dd-f56397c9c20b"
echo "2, NVIDIA GeForce RTX 3090, GPU-99999999-1111-2222-3333-444444444444"
SMI_EOF
chmod +x "${tmp_whisper_smi}";

# Test 39a: transcription with default --device auto and --gpus 1
echo "Test 39a: bin/run-model transcription --gpus 1 --dry-run";
set +e;
output=$(NVIDIA_SMI="${tmp_whisper_smi}" "${RUN_MODEL}" transcription --gpus 1 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "transcription --gpus 1 --dry-run exits with code 0";
assert_contains "${output}" "lib/whisper_server.py" "Executes lib/whisper_server.py";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_5080}'" "Restricts CUDA_VISIBLE_DEVICES to GPU 1 for transcription with default device auto";

# Test 39b: transcription -d cuda --gpus 1,0 --dry-run
echo "Test 39b: bin/run-model transcription -d cuda -g 1,0 --dry-run";
set +e;
output=$(NVIDIA_SMI="${tmp_whisper_smi}" "${RUN_MODEL}" transcription -d cuda -g 1,0 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "transcription -d cuda -g 1,0 --dry-run exits with code 0";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_5080},${UUID_2080}'" "Orders GPU 1 primary, GPU 0 secondary for transcription";
assert_not_contains "${output}" "${UUID_3090}" "Excludes unlisted GPU 2";
assert_contains "${output}" "--device cuda" "Passes --device cuda to whisper_server.py";

# Test 39c: case-insensitive CUDA and cuda:1 ordinal
echo "Test 39c: bin/run-model transcription -d CUDA / cuda:1 with --gpus";
set +e;
output=$(NVIDIA_SMI="${tmp_whisper_smi}" "${RUN_MODEL}" transcription -d CUDA --gpus "rtx 5080" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "transcription -d CUDA --gpus 'rtx 5080' exits with code 0";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_5080}'" "Resolves GPUs for uppercase CUDA";

set +e;
output=$(NVIDIA_SMI="${tmp_whisper_smi}" "${RUN_MODEL}" transcription -d cuda:1 --gpus 1,0 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "transcription -d cuda:1 --gpus 1,0 exits with code 0";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_5080},${UUID_2080}'" "Resolves GPUs for cuda:1";

# Test 39d: GPUS env var, CLI override, and --gpus all for transcription
echo "Test 39d: GPUS env var, CLI override, and --gpus all for transcription";
set +e;
output=$(GPUS="2" NVIDIA_SMI="${tmp_whisper_smi}" "${RUN_MODEL}" transcription -d cuda --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "GPUS=2 transcription -d cuda exits with code 0";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_3090}'" "Honors GPUS env var for transcription";

set +e;
output=$(GPUS="2" NVIDIA_SMI="${tmp_whisper_smi}" "${RUN_MODEL}" transcription -d cuda --gpus 0 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "CLI --gpus overrides GPUS env var for transcription";
assert_contains "${output}" "CUDA_VISIBLE_DEVICES='${UUID_2080}'" "CLI --gpus overrides GPUS env var";

set +e;
output=$(GPUS="1" "${RUN_MODEL}" transcription -d cuda --gpus all --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--gpus all exits with code 0 for transcription";
assert_not_contains "${output}" "CUDA_VISIBLE_DEVICES" "--gpus all leaves CUDA_VISIBLE_DEVICES untouched";

# Test 39e: non-CUDA device handling (cpu / mps)
echo "Test 39e: transcription --gpus with non-CUDA devices (cpu / mps)";
set +e;
output=$(NVIDIA_SMI="${tmp_whisper_smi}" "${RUN_MODEL}" transcription -d cpu --gpus 1 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects explicit --gpus 1 with -d cpu with exit code 1";
assert_contains "${output}" "cuda" "Error explains --gpus requires cuda or auto device";

set +e;
output=$(NVIDIA_SMI="${tmp_whisper_smi}" "${RUN_MODEL}" transcription -d mps --gpus 1 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects explicit --gpus 1 with -d mps with exit code 1";
assert_contains "${output}" "cuda" "Error explains --gpus requires cuda or auto device for mps";

set +e;
output=$("${RUN_MODEL}" transcription -d cpu --gpus all --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Allows --gpus all with -d cpu with exit code 0";
assert_not_contains "${output}" "CUDA_VISIBLE_DEVICES" "Leaves CUDA_VISIBLE_DEVICES untouched for -d cpu --gpus all";

set +e;
output=$(GPUS="1" NVIDIA_SMI="/nonexistent/nvidia-smi" "${RUN_MODEL}" transcription -d cpu --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Ignores GPUS env var when -d cpu";
assert_not_contains "${output}" "CUDA_VISIBLE_DEVICES" "Does not set CUDA_VISIBLE_DEVICES when -d cpu";

set +e;
output=$(GPUS="1" NVIDIA_SMI="/nonexistent/nvidia-smi" "${RUN_MODEL}" transcription -d mps --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Ignores GPUS env var when -d mps";
assert_not_contains "${output}" "CUDA_VISIBLE_DEVICES" "Does not set CUDA_VISIBLE_DEVICES when -d mps";

# Test 39f: conflict with pre-set CUDA_VISIBLE_DEVICES and missing nvidia-smi for transcription
echo "Test 39f: CUDA_VISIBLE_DEVICES conflict and missing nvidia-smi for transcription";
set +e;
output=$(CUDA_VISIBLE_DEVICES="GPU-anything" GPUS="1" NVIDIA_SMI="${tmp_whisper_smi}" "${RUN_MODEL}" transcription -d cuda --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects pre-set CUDA_VISIBLE_DEVICES with exit code 1";
assert_contains "${output}" "cannot be combined" "Error explains CUDA_VISIBLE_DEVICES conflict";

set +e;
output=$(NVIDIA_SMI="/nonexistent/nvidia-smi" "${RUN_MODEL}" transcription -d cuda --gpus 1 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects missing nvidia-smi for transcription -d cuda --gpus 1";
assert_contains "${output}" "nvidia-smi not found" "Error explains missing nvidia-smi";

rm -f "${tmp_whisper_smi}";

echo "";
echo "=== Test Summary ===";
echo "Passed: ${PASSED}";
echo "Failed: ${FAILED}";

if [[ "${FAILED}" -gt 0 ]]; then
  exit 1;
fi

exit 0;
