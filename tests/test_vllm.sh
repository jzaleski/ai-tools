#!/usr/bin/env bash

set -e;

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)";
CONFIGURE_VLLM="${REPO_ROOT}/bin/configure-vllm";
BOOTSTRAP="${REPO_ROOT}/bin/bootstrap";
REQUIREMENTS="${REPO_ROOT}/requirements.txt";

mkdir -p /tmp/opencode;
TEST_TMP_DIR="$(mktemp -d /tmp/opencode/test-vllm.XXXXXX)";
cleanup() {
  rm -rf "${TEST_TMP_DIR}";
}
trap cleanup EXIT;

PASSED=0;
FAILED=0;

assert_contains() {
  local output="${1}";
  local expected="${2}";
  local description="${3}";

  if echo "${output}" | grep -qF -- "${expected}"; then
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

  if ! echo "${output}" | grep -qF -- "${unexpected}"; then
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

assert_not_exists() {
  local target="${1}";
  local description="${2}";

  if [[ ! -e "${target}" && ! -L "${target}" ]]; then
    echo "  [PASS] ${description}";
    PASSED=$((PASSED + 1));
  else
    echo "  [FAIL] ${description} (unexpectedly exists: ${target})";
    FAILED=$((FAILED + 1));
  fi
}

echo "=== Running vLLM Test Harness ===";

# =============================================================================
# Section 1: requirements.txt, bin/bootstrap, and bin/configure-vllm
# =============================================================================

# Test 1: requirements.txt contains huggingface_hub, openai-whisper, torch
echo "Test 1: requirements.txt dependencies";
req_content="$(cat "${REQUIREMENTS}")";
assert_contains "${req_content}" "huggingface_hub" "requirements.txt contains huggingface_hub";
assert_contains "${req_content}" "openai-whisper" "requirements.txt contains openai-whisper";
assert_contains "${req_content}" "torch" "requirements.txt contains torch";

# Test 2: bin/bootstrap includes configure-vllm after configure-llama-dot-cpp
echo "Test 2: bin/bootstrap includes configure-vllm after configure-llama-dot-cpp";
bootstrap_content="$(cat "${BOOTSTRAP}")";
assert_contains "${bootstrap_content}" "configure-vllm" "bin/bootstrap contains configure-vllm";
llama_line="$(grep -n "configure-llama-dot-cpp" "${BOOTSTRAP}" | head -n 1 | cut -d: -f1)";
llama_line="${llama_line:-0}";
vllm_line="$(grep -n "configure-vllm" "${BOOTSTRAP}" | head -n 1 | cut -d: -f1)";
vllm_line="${vllm_line:-0}";
if [[ "${llama_line}" -gt 0 && "${vllm_line}" -gt "${llama_line}" ]]; then
  echo "  [PASS] configure-vllm appears after configure-llama-dot-cpp in bin/bootstrap";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected configure-vllm (line ${vllm_line}) after configure-llama-dot-cpp (line ${llama_line})";
  FAILED=$((FAILED + 1));
fi

# Test 3: bin/configure-vllm --help
echo "Test 3: bin/configure-vllm --help";
set +e;
output=$("${CONFIGURE_VLLM}" --help 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "EXTENDED_BOOTSTRAP" "Help mentions EXTENDED_BOOTSTRAP";
assert_contains "${output}" "VLLM_VENV_DIR" "Help mentions VLLM_VENV_DIR";

# Test 3b: bin/configure-vllm rejects unknown flag
echo "Test 3b: bin/configure-vllm unknown flag";
set +e;
output=$("${CONFIGURE_VLLM}" --no-such-flag 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects unknown flag with exit code 1";
assert_contains "${output}" "Unknown" "Prints unknown option error";

# Test 4: Darwin zero-side-effect short-circuit
echo "Test 4: bin/configure-vllm Darwin zero-side-effect short-circuit";
darwin_home="${TEST_TMP_DIR}/darwin-home";
mkdir -p "${darwin_home}";
set +e;
output=$(HOME="${darwin_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin "${CONFIGURE_VLLM}" 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 on Darwin";
assert_contains "${output}" "Linux" "Skip notice mentions Linux";
assert_not_exists "${darwin_home}/.bashrc" "Does not create .bashrc on Darwin";
assert_not_exists "${darwin_home}/.zshrc" "Does not create .zshrc on Darwin";
assert_not_exists "${darwin_home}/.local/share/vllm" "Does not create .local/share/vllm on Darwin";
assert_not_exists "${darwin_home}/.local/bin" "Does not create .local/bin on Darwin";

# Test 5: EXTENDED_BOOTSTRAP unset on Linux
echo "Test 5: bin/configure-vllm with EXTENDED_BOOTSTRAP unset";
no_ext_home="${TEST_TMP_DIR}/no-ext-home";
mkdir -p "${no_ext_home}";
set +e;
output=$(HOME="${no_ext_home}" EXTENDED_BOOTSTRAP="" VLLM_UNAME_S=Linux "${CONFIGURE_VLLM}" 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 when EXTENDED_BOOTSTRAP is unset";
assert_contains "${output}" "EXTENDED_BOOTSTRAP is not set" "Prints EXTENDED_BOOTSTRAP skip message";

# Test 6: Missing CUDA on Linux
echo "Test 6: bin/configure-vllm with missing CUDA";
no_cuda_home="${TEST_TMP_DIR}/no-cuda-home";
mkdir -p "${no_cuda_home}";
set +e;
output=$(HOME="${no_cuda_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=false "${CONFIGURE_VLLM}" 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 when CUDA is absent";
assert_contains "${output}" "CUDA not detected" "Prints CUDA skip message";

# Test 7: --dry-run on Linux with CUDA
echo "Test 7: bin/configure-vllm --dry-run";
dry_home="${TEST_TMP_DIR}/dry-run-home";
mkdir -p "${dry_home}";
set +e;
output=$(HOME="${dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true "${CONFIGURE_VLLM}" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 on --dry-run";
assert_contains "${output}" "${dry_home}/.local/share/vllm/venv" "Prints planned VLLM_VENV_DIR";
assert_contains "${output}" "${dry_home}/.local/bin/vllm" "Prints planned symlink destination";
assert_not_exists "${dry_home}/.local/share/vllm/venv" "Does not create VLLM_VENV_DIR on --dry-run";
assert_not_exists "${dry_home}/.local/bin/vllm" "Does not create symlink on --dry-run";
assert_not_exists "${dry_home}/.bashrc" "Does not create .bashrc on --dry-run";
assert_not_exists "${dry_home}/.zshrc" "Does not create .zshrc on --dry-run";

# Test 7b: Rejects unsupported Python version (< 3.11 or >= 3.15)
echo "Test 7b: bin/configure-vllm rejects unsupported Python version";
bad_py_home="${TEST_TMP_DIR}/bad-py-home";
mkdir -p "${bad_py_home}";
fake_py="${TEST_TMP_DIR}/fake-python-3.10";
cat > "${fake_py}" <<'EOF'
#!/usr/bin/env bash
echo "3 10"
EOF
chmod +x "${fake_py}";
set +e;
output=$(HOME="${bad_py_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true VLLM_PYTHON="${fake_py}" "${CONFIGURE_VLLM}" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects Python 3.10 with exit code 1";
assert_contains "${output}" "bin/configure-python" "Error message directs user to bin/configure-python";

# Test 8: --resolve-spec offline fixtures
echo "Test 8: bin/configure-vllm --resolve-spec offline fixtures";
fixtures_dir="${TEST_TMP_DIR}/fixtures";
mkdir -p "${fixtures_dir}/nightly/vllm";

# Fixture A: PyPI 0.35.0 (< 0.36.0) + nightly HTML with aarch64 CUDA, +cpu, and x86_64 wheels
cat > "${fixtures_dir}/pypi-0.35.0.json" <<'EOF'
{
  "releases": {
    "0.35.0": [
      {"filename": "vllm-0.35.0-cp38-abi3-manylinux1_x86_64.whl", "yanked": false}
    ],
    "0.36.0rc1": [
      {"filename": "vllm-0.36.0rc1-cp38-abi3-manylinux_2_28_aarch64.whl", "yanked": false}
    ],
    "0.36.0": [
      {"filename": "vllm-0.36.0-cp38-abi3-manylinux_2_28_aarch64.whl", "yanked": true}
    ]
  }
}
EOF

cat > "${fixtures_dir}/nightly/vllm/index.html" <<'EOF'
<!DOCTYPE html>
<html>
<body>
  <a href="vllm-0.35.0rc1.dev800%2Bg111111111-cp38-abi3-manylinux_2_28_aarch64.whl">older aarch64</a>
  <a href="vllm-0.35.0rc1.dev863%2Bga7369709c-cp38-abi3-manylinux_2_28_aarch64.whl">latest aarch64 cuda</a>
  <a href="vllm-0.35.0rc1.dev863%2Bga7369709c%2Bcpu-cp38-abi3-manylinux_2_39_aarch64.whl">aarch64 cpu</a>
  <a href="vllm-0.35.0rc1.dev863%2Bga7369709c-cp38-abi3-manylinux_2_28_x86_64.whl">x86_64 cuda</a>
</body>
</html>
EOF

set +e;
output=$(
  VLLM_PYPI_JSON_URL="file://${fixtures_dir}/pypi-0.35.0.json" \
  VLLM_NIGHTLY_INDEX_URL="file://${fixtures_dir}/nightly" \
  VLLM_UNAME_M="aarch64" \
  VLLM_USE_NIGHTLY="auto" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Fixture A exits with code 0";
assert_contains "${output}" "vllm-0.35.0rc1.dev863%2Bga7369709c-cp38-abi3-manylinux_2_28_aarch64.whl" "Fixture A selects latest CUDA aarch64 nightly wheel";
assert_not_contains "${output}" "cpu" "Fixture A excludes +cpu wheel";
assert_not_contains "${output}" "x86_64" "Fixture A excludes x86_64 wheel";
assert_not_contains "${output}" "dev800" "Fixture A prefers latest dev863 over dev800";

# Fixture B: PyPI 0.36.0 stable release
cat > "${fixtures_dir}/pypi-0.36.0.json" <<'EOF'
{
  "releases": {
    "0.35.0": [
      {"filename": "vllm-0.35.0-cp38-abi3-manylinux1_x86_64.whl", "yanked": false}
    ],
    "0.36.0": [
      {"filename": "vllm-0.36.0-cp38-abi3-manylinux_2_28_aarch64.whl", "yanked": false}
    ]
  }
}
EOF

set +e;
output=$(
  VLLM_PYPI_JSON_URL="file://${fixtures_dir}/pypi-0.36.0.json" \
  VLLM_NIGHTLY_INDEX_URL="file://${fixtures_dir}/nightly" \
  VLLM_UNAME_M="aarch64" \
  VLLM_USE_NIGHTLY="auto" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Fixture B exits with code 0";
assert_contains "${output}" "vllm>=0.36.0" "Fixture B selects vllm>=0.36.0 when PyPI has non-yanked 0.36.0";

# Fixture C: VLLM_WHEEL_URL override
set +e;
output=$(
  VLLM_WHEEL_URL="https://example.test/custom.whl" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Fixture C exits with code 0";
assert_contains "${output}" "https://example.test/custom.whl" "Fixture C returns VLLM_WHEEL_URL verbatim";

# Fixture D: VLLM_VERSION pin
set +e;
output=$(
  VLLM_VERSION="0.36.1" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Fixture D exits with code 0";
assert_contains "${output}" "vllm==0.36.1" "Fixture D formats plain VLLM_VERSION as vllm==0.36.1";

# Fixture D2: VLLM_VERSION with comparison operator
set +e;
output=$(
  VLLM_VERSION=">=0.36.0" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Fixture D2 exits with code 0";
assert_contains "${output}" "vllm>=0.36.0" "Fixture D2 preserves comparison operator in VLLM_VERSION";

# Fixture E: VLLM_USE_NIGHTLY=false forces stable specifier
set +e;
output=$(
  VLLM_USE_NIGHTLY="false" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Fixture E exits with code 0";
assert_contains "${output}" "vllm>=0.36.0" "Fixture E returns vllm>=0.36.0 when VLLM_USE_NIGHTLY=false";

# Fixture F: Missing matching architecture wheel exits 1 with VLLM_WHEEL_URL hint
set +e;
output=$(
  VLLM_PYPI_JSON_URL="file://${fixtures_dir}/pypi-0.35.0.json" \
  VLLM_NIGHTLY_INDEX_URL="file://${fixtures_dir}/nightly" \
  VLLM_UNAME_M="s390x" \
  VLLM_USE_NIGHTLY="auto" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>&1
);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Fixture F exits with code 1 when no wheel matches arch";
assert_contains "${output}" "VLLM_WHEEL_URL" "Fixture F suggests VLLM_WHEEL_URL override";

# =============================================================================
# Summary
# =============================================================================
echo "";
echo "=== Test Summary ===";
echo "Passed: ${PASSED}";
echo "Failed: ${FAILED}";

if [[ "${FAILED}" -gt 0 ]]; then
  exit 1;
fi

exit 0;
