#!/usr/bin/env bash

set -e;

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)";
CONFIGURE_VLLM="${REPO_ROOT}/bin/configure-vllm";
RUN_MODEL="${REPO_ROOT}/bin/run-model";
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

assert_exists() {
  local target="${1}";
  local description="${2}";

  if [[ -e "${target}" || -L "${target}" ]]; then
    echo "  [PASS] ${description}";
    PASSED=$((PASSED + 1));
  else
    echo "  [FAIL] ${description} (expected to exist: ${target})";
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
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_NIGHTLY_INDEX_URL -u VLLM_VENV_DIR -u VLLM_PYTHON \
  HOME="${dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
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
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR \
  HOME="${bad_py_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true VLLM_PYTHON="${fake_py}" \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects Python 3.10 with exit code 1";
assert_contains "${output}" "bin/configure-python" "Error message directs user to bin/configure-python";

# Test 7c: --dry-run install_mode wording per VLLM_USE_NIGHTLY value
echo "Test 7c: bin/configure-vllm --dry-run install_mode wording";
set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_NIGHTLY_INDEX_URL -u VLLM_VENV_DIR -u VLLM_PYTHON \
  HOME="${dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true VLLM_USE_NIGHTLY=false \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--dry-run with VLLM_USE_NIGHTLY=false exits with code 0";
assert_contains "${output}" "PyPI vllm>=0.36.0" "--dry-run with VLLM_USE_NIGHTLY=false describes PyPI vllm>=0.36.0";
assert_not_contains "${output}" "wheels.vllm.ai" "--dry-run with VLLM_USE_NIGHTLY=false omits nightly URL";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_NIGHTLY_INDEX_URL -u VLLM_VENV_DIR -u VLLM_PYTHON \
  HOME="${dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true VLLM_USE_NIGHTLY=true \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--dry-run with VLLM_USE_NIGHTLY=true exits with code 0";
assert_contains "${output}" "nightly wheel from https://wheels.vllm.ai/nightly" "--dry-run with VLLM_USE_NIGHTLY=true describes nightly wheel";
assert_not_contains "${output}" "PyPI" "--dry-run with VLLM_USE_NIGHTLY=true omits PyPI";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_NIGHTLY_INDEX_URL -u VLLM_VENV_DIR -u VLLM_PYTHON \
  HOME="${dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true VLLM_USE_NIGHTLY=auto \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--dry-run with VLLM_USE_NIGHTLY=auto exits with code 0";
assert_contains "${output}" "PyPI >=0.36.0 else nightly from https://wheels.vllm.ai/nightly" "--dry-run with VLLM_USE_NIGHTLY=auto describes PyPI else nightly";

# Test 7d: --dry-run rejects invalid VLLM_USE_NIGHTLY
echo "Test 7d: bin/configure-vllm --dry-run rejects invalid VLLM_USE_NIGHTLY";
bad_nightly_err="${TEST_TMP_DIR}/dry-run-bad-nightly.err";
set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_VENV_DIR -u VLLM_PYTHON \
  HOME="${dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true VLLM_USE_NIGHTLY=fasle \
  "${CONFIGURE_VLLM}" --dry-run 2>"${bad_nightly_err}"
);
status=$?;
set -e;
stderr_out="$(cat "${bad_nightly_err}")";
assert_exit_code 1 "${status}" "--dry-run rejects VLLM_USE_NIGHTLY=fasle with exit code 1";
assert_contains "${stderr_out}" "VLLM_USE_NIGHTLY" "--dry-run writes VLLM_USE_NIGHTLY error to stderr";

# Test 7e: Relative and tilde VLLM_VENV_DIR resolve to absolute paths
echo "Test 7e: bin/configure-vllm resolves relative and tilde VLLM_VENV_DIR";
set +e;
output=$(
  cd "${TEST_TMP_DIR}" && \
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_PYTHON \
  HOME="${dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true VLLM_VENV_DIR="rel-venv" \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--dry-run with relative VLLM_VENV_DIR exits with code 0";
assert_contains "${output}" "-> ${TEST_TMP_DIR}/rel-venv/bin/vllm" "Resolves relative VLLM_VENV_DIR to absolute path for symlink";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_PYTHON \
  HOME="${dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true VLLM_VENV_DIR="~/tilde-venv" \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--dry-run with tilde VLLM_VENV_DIR exits with code 0";
assert_contains "${output}" "-> ${dry_home}/tilde-venv/bin/vllm" "Expands tilde in VLLM_VENV_DIR to absolute path for symlink";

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
  <a href="vllm-0.35.0rc1.dev863%2Bga7369709c.cpu-cp38-abi3-manylinux_2_39_aarch64.whl">aarch64 dot-cpu</a>
  <a href="vllm-0.35.0rc1.dev863%2Bga7369709c%2Bcpu-cp38-abi3-manylinux_2_39_aarch64.whl">aarch64 plus-cpu</a>
  <a href="vllm-0.35.0rc1.dev863%2Bga7369709c-cp38-abi3-manylinux_2_28_x86_64.whl">x86_64 cuda</a>
</body>
</html>
EOF

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_UNAME_M \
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
assert_not_contains "${output}" "cpu" "Fixture A excludes +cpu and .cpu wheels";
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
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_UNAME_M \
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
  env -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_UNAME_M \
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
  env -u VLLM_WHEEL_URL -u VLLM_USE_NIGHTLY -u VLLM_UNAME_M \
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
  env -u VLLM_WHEEL_URL -u VLLM_USE_NIGHTLY -u VLLM_UNAME_M \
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
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_UNAME_M \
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
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_UNAME_M \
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

# Fixture G: PEP 440 pre-release ordering (rc1.dev863 beats a1.dev10)
mkdir -p "${fixtures_dir}/nightly-pep440/vllm";
cat > "${fixtures_dir}/nightly-pep440/vllm/index.html" <<'EOF'
<!DOCTYPE html>
<html>
<body>
  <a href="vllm-0.35.0rc1.dev863%2Bga7369709c-cp38-abi3-manylinux_2_28_aarch64.whl">rc1 dev863</a>
  <a href="vllm-0.35.0a1.dev10%2Bg123-cp38-abi3-manylinux_2_28_aarch64.whl">a1 dev10</a>
</body>
</html>
EOF

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_UNAME_M \
  VLLM_PYPI_JSON_URL="file://${fixtures_dir}/pypi-0.35.0.json" \
  VLLM_NIGHTLY_INDEX_URL="file://${fixtures_dir}/nightly-pep440" \
  VLLM_UNAME_M="aarch64" \
  VLLM_USE_NIGHTLY="true" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Fixture G exits with code 0";
assert_contains "${output}" "vllm-0.35.0rc1.dev863%2Bga7369709c-cp38-abi3-manylinux_2_28_aarch64.whl" "Fixture G ranks 0.35.0rc1.dev863 above 0.35.0a1.dev10";
assert_not_contains "${output}" "0.35.0a1.dev10" "Fixture G does not select 0.35.0a1.dev10";

# Fixture H: Invalid VLLM_USE_NIGHTLY exits 1 with stderr error
bad_spec_err="${TEST_TMP_DIR}/resolve-bad-nightly.err";
set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_UNAME_M \
  VLLM_PYPI_JSON_URL="file://${fixtures_dir}/pypi-0.35.0.json" \
  VLLM_NIGHTLY_INDEX_URL="file://${fixtures_dir}/nightly" \
  VLLM_UNAME_M="aarch64" \
  VLLM_USE_NIGHTLY="fasle" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>"${bad_spec_err}"
);
status=$?;
set -e;
stderr_out="$(cat "${bad_spec_err}")";
assert_exit_code 1 "${status}" "Fixture H rejects VLLM_USE_NIGHTLY=fasle with exit code 1";
assert_contains "${stderr_out}" "VLLM_USE_NIGHTLY" "Fixture H prints VLLM_USE_NIGHTLY error to stderr";

bad_spec_err2="${TEST_TMP_DIR}/resolve-bad-nightly2.err";
set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_UNAME_M \
  VLLM_USE_NIGHTLY="0" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>"${bad_spec_err2}"
);
status=$?;
set -e;
stderr_out2="$(cat "${bad_spec_err2}")";
assert_exit_code 1 "${status}" "Fixture H2 rejects VLLM_USE_NIGHTLY=0 with exit code 1";
assert_contains "${stderr_out2}" "VLLM_USE_NIGHTLY" "Fixture H2 prints VLLM_USE_NIGHTLY error to stderr";

# Fixture I: Python/ABI tag filtering rejects incompatible cp312-cp312 wheel and accepts matching cp tag
py_mm="$(python3 -c 'import sys; print(f"{sys.version_info[0]}{sys.version_info[1]}")')";
incompat_cp="cp312";
if [[ "${py_mm}" == "312" ]]; then
  incompat_cp="cp311";
fi
mkdir -p "${fixtures_dir}/nightly-abi/vllm";
cat > "${fixtures_dir}/nightly-abi/vllm/index.html" <<EOF
<!DOCTYPE html>
<html>
<body>
  <a href="vllm-0.35.0rc1.dev863%2Bga7369709c-cp38-abi3-manylinux_2_28_aarch64.whl">abi3 wheel</a>
  <a href="vllm-0.35.0rc1.dev999%2Bgdeadbeef-${incompat_cp}-${incompat_cp}-manylinux_2_28_aarch64.whl">incompatible cp wheel</a>
</body>
</html>
EOF

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_UNAME_M -u VLLM_PYTHON \
  VLLM_PYPI_JSON_URL="file://${fixtures_dir}/pypi-0.35.0.json" \
  VLLM_NIGHTLY_INDEX_URL="file://${fixtures_dir}/nightly-abi" \
  VLLM_UNAME_M="aarch64" \
  VLLM_USE_NIGHTLY="true" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Fixture I exits with code 0";
assert_contains "${output}" "vllm-0.35.0rc1.dev863%2Bga7369709c-cp38-abi3-manylinux_2_28_aarch64.whl" "Fixture I selects compatible cp38-abi3 wheel";
assert_not_contains "${output}" "${incompat_cp}-${incompat_cp}" "Fixture I rejects incompatible ${incompat_cp}-${incompat_cp} wheel";

mkdir -p "${fixtures_dir}/nightly-abi-match/vllm";
cat > "${fixtures_dir}/nightly-abi-match/vllm/index.html" <<EOF
<!DOCTYPE html>
<html>
<body>
  <a href="vllm-0.35.0rc1.dev863%2Bga7369709c-cp38-abi3-manylinux_2_28_aarch64.whl">abi3 wheel</a>
  <a href="vllm-0.35.0rc1.dev999%2Bg12345678-cp${py_mm}-cp${py_mm}-manylinux_2_28_aarch64.whl">matching cp wheel</a>
</body>
</html>
EOF

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_UNAME_M -u VLLM_PYTHON \
  VLLM_PYPI_JSON_URL="file://${fixtures_dir}/pypi-0.35.0.json" \
  VLLM_NIGHTLY_INDEX_URL="file://${fixtures_dir}/nightly-abi-match" \
  VLLM_UNAME_M="aarch64" \
  VLLM_USE_NIGHTLY="true" \
  "${CONFIGURE_VLLM}" --resolve-spec 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Fixture I2 exits with code 0";
assert_contains "${output}" "cp${py_mm}-cp${py_mm}" "Fixture I2 accepts higher-version wheel matching target cp${py_mm}";

# =============================================================================
# Section 2: bin/run-model multi --vllm
# =============================================================================

# Test 9: bin/run-model --help documents --vllm, --gpu-memory-utilization, --download-only
echo "Test 9: bin/run-model --help documents vLLM flags";
set +e;
output=$("${RUN_MODEL}" --help 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "--vllm" "Help documents --vllm";
assert_contains "${output}" "--gpu-memory-utilization" "Help documents --gpu-memory-utilization";
assert_contains "${output}" "--download-only" "Help documents --download-only";

# Test 10: bin/run-model multi --vllm --dry-run defaults
echo "Test 10: bin/run-model multi --vllm --dry-run defaults";
default_models_dir="${TEST_TMP_DIR}/default-models";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S \
  MODELS_DIR="${default_models_dir}" \
  "${RUN_MODEL}" multi --vllm --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "VLLM_USE_RUST_FRONTEND=1" "Sets VLLM_USE_RUST_FRONTEND=1";
assert_contains "${output}" "VLLM_ENGINE_READY_TIMEOUT_S=1800" "Sets VLLM_ENGINE_READY_TIMEOUT_S=1800";
assert_contains "${output}" "serve" "Invokes vllm serve";
assert_contains "${output}" "${default_models_dir}/primitive-ai/Qwen4-35B-A3B-NVFP4A16" "Uses default HF model path under MODELS_DIR";
assert_contains "${output}" "--served-model-name jzaleski/multi" "Serves under alias jzaleski/multi";
assert_contains "${output}" "--host 127.0.0.1" "Defaults to host 127.0.0.1";
assert_contains "${output}" "--port 8080" "Defaults to port 8080";
assert_contains "${output}" "--trust-remote-code" "Includes --trust-remote-code";
assert_contains "${output}" "--enable-prefix-caching" "Includes --enable-prefix-caching";
assert_contains "${output}" "--tensor-parallel-size 1" "Includes --tensor-parallel-size 1";
assert_contains "${output}" "--max-model-len 65536" "Defaults --max-model-len to 65536";
assert_contains "${output}" "--disable-flashinfer-autotune" "Includes --disable-flashinfer-autotune";
assert_contains "${output}" "--kv-cache-dtype nvfp4" "Includes --kv-cache-dtype nvfp4";
assert_contains "${output}" "--attention-config.indexer_kv_dtype fp8" "Includes --attention-config.indexer_kv_dtype fp8";
assert_contains "${output}" "--gpu-memory-utilization 0.60" "Defaults --gpu-memory-utilization to 0.60";
assert_contains "${output}" "--quantization-config" "Includes --quantization-config for lm_head";
assert_contains "${output}" '"*lm_head":{"weight":"int4_per_group_32_asym"}' "Quantizes shared lm_head to int4_per_group_32_asym";
assert_contains "${output}" "--enable-auto-tool-choice" "Includes --enable-auto-tool-choice";
assert_contains "${output}" "--tool-call-parser qwen4" "Includes --tool-call-parser qwen4";
assert_contains "${output}" "--reasoning-parser qwen4" "Includes --reasoning-parser qwen4";
assert_contains "${output}" '"method":"mtp"' "Includes MTP speculative method";
assert_contains "${output}" '"num_speculative_tokens":4' "Includes 4 speculative tokens";
assert_contains "${output}" '"index_share_for_mtp_iteration":true' "Includes index_share_for_mtp_iteration";

# Test 11: Dual-stack HOST normalization under --vllm
echo "Test 11: bin/run-model multi --vllm dual-stack HOST normalization";
stderr_file="${TEST_TMP_DIR}/dualstack1.err";
set +e;
output=$(HOST="0.0.0.0,::" "${RUN_MODEL}" multi --vllm --dry-run 2>"${stderr_file}");
status=$?;
set -e;
stderr_out="$(cat "${stderr_file}")";
assert_exit_code 0 "${status}" "HOST='0.0.0.0,::' exits with code 0";
assert_contains "${output}" "--host ::" "Normalizes HOST='0.0.0.0,::' to --host ::";
assert_not_contains "${output}" "--host 0.0.0.0,::" "Does not pass comma-separated host 0.0.0.0,:: to vllm";
assert_contains "${stderr_out}" "normalizing HOST='0.0.0.0,::' to '::'" "Logs normalization notice to stderr for 0.0.0.0,::";

stderr_file2="${TEST_TMP_DIR}/dualstack2.err";
set +e;
output=$(HOST="::,0.0.0.0" "${RUN_MODEL}" multi --vllm --dry-run 2>"${stderr_file2}");
status=$?;
set -e;
stderr_out2="$(cat "${stderr_file2}")";
assert_exit_code 0 "${status}" "HOST='::,0.0.0.0' exits with code 0";
assert_contains "${output}" "--host ::" "Normalizes HOST='::,0.0.0.0' to --host ::";
assert_not_contains "${output}" "--host ::,0.0.0.0" "Does not pass comma-separated host ::,0.0.0.0 to vllm";
assert_contains "${stderr_out2}" "normalizing HOST='::,0.0.0.0' to '::'" "Logs normalization notice to stderr for ::,0.0.0.0";

# Test 12: CLI overrides (-q accepted/ignored, -p, -c, --gpu-memory-utilization, extra args)
echo "Test 12: bin/run-model multi --vllm CLI overrides";
set +e;
output=$("${RUN_MODEL}" multi --vllm -q 6 -p 8081 -c 262144 --gpu-memory-utilization 0.80 --dry-run -- --language-model-only 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "CLI overrides exit with code 0 (including ignored -q 6)";
assert_contains "${output}" "--port 8081" "Overrides port to 8081";
assert_contains "${output}" "--max-model-len 262144" "Overrides max-model-len to 262144";
assert_contains "${output}" "--gpu-memory-utilization 0.80" "Overrides gpu-memory-utilization to 0.80";
assert_contains "${output}" "--language-model-only" "Passes through extra args after --";

# Test 12b: Equals-style CLI overrides (--gpu-memory-utilization=..., -c=...)
echo "Test 12b: bin/run-model multi --vllm equals-style CLI overrides";
set +e;
output=$("${RUN_MODEL}" multi --vllm -c=131072 --gpu-memory-utilization=0.82 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Equals-style overrides exit with code 0";
assert_contains "${output}" "--max-model-len 131072" "Parses -c=131072";
assert_contains "${output}" "--gpu-memory-utilization 0.82" "Parses --gpu-memory-utilization=0.82";

# Test 13: Environment variable overrides
echo "Test 13: bin/run-model multi --vllm environment overrides";
set +e;
output=$(
  CTX_SIZE=131072 GPU_MEMORY_UTILIZATION=0.70 PORT=8089 HOST=0.0.0.0 \
  "${RUN_MODEL}" multi --vllm --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Env overrides exit with code 0";
assert_contains "${output}" "--max-model-len 131072" "Respects CTX_SIZE env var";
assert_contains "${output}" "--gpu-memory-utilization 0.70" "Respects GPU_MEMORY_UTILIZATION env var";
assert_contains "${output}" "--port 8089" "Respects PORT env var";
assert_contains "${output}" "--host 0.0.0.0" "Respects HOST env var";

# Test 14: Local directory model path
echo "Test 14: bin/run-model multi --vllm local directory model path";
local_models_root="${TEST_TMP_DIR}/models-root";
set +e;
output=$(MODELS_DIR="${local_models_root}" "${RUN_MODEL}" multi --vllm -m /tmp/opencode/local-model --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Local model path exits with code 0";
assert_contains "${output}" "serve /tmp/opencode/local-model" "Passes local model path directly to vllm serve";
assert_not_contains "${output}" "${local_models_root}" "Does not prefix local path with MODELS_DIR";

set +e;
output=$(HOME="/tmp/opencode/fake-home" MODELS_DIR="${local_models_root}" "${RUN_MODEL}" multi --vllm -m "~/my-qwen4" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Tilde local model path exits with code 0";
assert_contains "${output}" "serve /tmp/opencode/fake-home/my-qwen4" "Expands leading ~ in local model path";
assert_not_contains "${output}" "${local_models_root}" "Does not prefix tilde path with MODELS_DIR";

# Test 15: Stubbed hf & vllm download/sentinel lifecycle
echo "Test 15: bin/run-model multi --vllm stubbed hf & vllm lifecycle";
stub_dir="${TEST_TMP_DIR}/stubs";
mkdir -p "${stub_dir}";
hf_log="${TEST_TMP_DIR}/hf.log";
vllm_log="${TEST_TMP_DIR}/vllm.log";

stub_hf="${stub_dir}/hf";
cat > "${stub_hf}" <<'EOF'
#!/usr/bin/env bash
set -e;
echo "$*" >> "${STUB_HF_LOG}";
local_dir="";
args=("$@");
for ((i=0; i<${#args[@]}; i++)); do
  if [[ "${args[$i]}" == "--local-dir" ]]; then
    local_dir="${args[$((i+1))]}";
  fi
done
if [[ -n "${local_dir}" ]]; then
  mkdir -p "${local_dir}";
  echo '{"model_type":"qwen4_moe"}' > "${local_dir}/config.json";
fi
if [[ "${STUB_HF_FAIL:-0}" == "1" ]]; then
  echo "Simulated hf download failure" >&2;
  exit 1;
fi
exit 0;
EOF
chmod +x "${stub_hf}";

stub_vllm="${stub_dir}/vllm";
cat > "${stub_vllm}" <<'EOF'
#!/usr/bin/env bash
set -e;
echo "VLLM_USE_RUST_FRONTEND=${VLLM_USE_RUST_FRONTEND:-} VLLM_ENGINE_READY_TIMEOUT_S=${VLLM_ENGINE_READY_TIMEOUT_S:-} $*" >> "${STUB_VLLM_LOG}";
exit 0;
EOF
chmod +x "${stub_vllm}";

# 15a: First run (no sentinel) downloads via hf, writes sentinel, then execs vllm
models_life="${TEST_TMP_DIR}/models-lifecycle";
expected_model_dir="${models_life}/primitive-ai/Qwen4-35B-A3B-NVFP4A16";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S \
  MODELS_DIR="${models_life}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" multi --vllm 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "First run exits with code 0";
assert_contains "${hf_log_content}" "download primitive-ai/Qwen4-35B-A3B-NVFP4A16 --local-dir ${expected_model_dir}" "First run invokes hf download with --local-dir";
assert_exists "${expected_model_dir}/.download-complete" "First run writes .download-complete sentinel";
assert_contains "${vllm_log_content}" "serve ${expected_model_dir}" "First run invokes vllm serve with downloaded model dir";
assert_contains "${vllm_log_content}" "VLLM_USE_RUST_FRONTEND=1" "First run exports VLLM_USE_RUST_FRONTEND=1 to vllm";
assert_contains "${vllm_log_content}" "VLLM_ENGINE_READY_TIMEOUT_S=1800" "First run exports VLLM_ENGINE_READY_TIMEOUT_S=1800 to vllm";

# 15b: Second run (sentinel exists) skips hf and invokes vllm directly
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S \
  MODELS_DIR="${models_life}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" multi --vllm 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "Second run exits with code 0";
if [[ -z "${hf_log_content}" ]]; then
  echo "  [PASS] Second run skips hf download when sentinel exists";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Second run unexpectedly invoked hf: '${hf_log_content}'";
  FAILED=$((FAILED + 1));
fi
assert_contains "${vllm_log_content}" "serve ${expected_model_dir}" "Second run invokes vllm serve";

# 15c: Failed hf download exits non-zero, leaves partial config.json, does NOT write sentinel, does NOT launch vllm
models_fail="${TEST_TMP_DIR}/models-fail";
fail_model_dir="${models_fail}/primitive-ai/Qwen4-35B-A3B-NVFP4A16";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  MODELS_DIR="${models_fail}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" STUB_HF_FAIL=1 \
  "${RUN_MODEL}" multi --vllm 2>&1
);
status=$?;
set -e;
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 1 "${status}" "Failed hf download exits with code 1";
assert_exists "${fail_model_dir}/config.json" "Partial download created config.json";
assert_not_exists "${fail_model_dir}/.download-complete" "Failed hf download does NOT create .download-complete sentinel";
if [[ -z "${vllm_log_content}" ]]; then
  echo "  [PASS] Failed hf download does not invoke vllm";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Failed hf download unexpectedly invoked vllm: '${vllm_log_content}'";
  FAILED=$((FAILED + 1));
fi

# 15d: --download-only downloads, writes sentinel, exits 0, and does NOT invoke vllm
models_dl_only="${TEST_TMP_DIR}/models-dl-only";
dl_only_model_dir="${models_dl_only}/primitive-ai/Qwen4-35B-A3B-NVFP4A16";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  MODELS_DIR="${models_dl_only}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" multi --vllm --download-only 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "--download-only exits with code 0";
assert_contains "${hf_log_content}" "download primitive-ai/Qwen4-35B-A3B-NVFP4A16 --local-dir ${dl_only_model_dir}" "--download-only invokes hf download";
assert_exists "${dl_only_model_dir}/.download-complete" "--download-only creates .download-complete sentinel";
if [[ -z "${vllm_log_content}" ]]; then
  echo "  [PASS] --download-only does not invoke vllm";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] --download-only unexpectedly invoked vllm: '${vllm_log_content}'";
  FAILED=$((FAILED + 1));
fi

# 15e: Missing vllm fails fast BEFORE hf download when sentinel is absent; --download-only still works
models_fast_fail="${TEST_TMP_DIR}/models-fast-fail";
fast_fail_model_dir="${models_fast_fail}/primitive-ai/Qwen4-35B-A3B-NVFP4A16";
: > "${hf_log}";
set +e;
output=$(
  MODELS_DIR="${models_fast_fail}" HF_BIN="${stub_hf}" VLLM_BIN="/nonexistent/vllm" \
  STUB_HF_LOG="${hf_log}" \
  "${RUN_MODEL}" multi --vllm 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
assert_exit_code 1 "${status}" "Missing vllm without sentinel exits with code 1";
assert_contains "${output}" "EXTENDED_BOOTSTRAP=true bin/configure-vllm" "Missing vllm without sentinel directs to configure-vllm";
if [[ -z "${hf_log_content}" ]]; then
  echo "  [PASS] Missing vllm fails fast without invoking hf download";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Missing vllm unexpectedly invoked hf before failing: '${hf_log_content}'";
  FAILED=$((FAILED + 1));
fi
assert_not_exists "${fast_fail_model_dir}/.download-complete" "Missing vllm does not create download sentinel";

: > "${hf_log}";
set +e;
output=$(
  MODELS_DIR="${models_fast_fail}" HF_BIN="${stub_hf}" VLLM_BIN="/nonexistent/vllm" \
  STUB_HF_LOG="${hf_log}" \
  "${RUN_MODEL}" multi --vllm --download-only 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
assert_exit_code 0 "${status}" "--download-only succeeds even when vllm binary is missing";
assert_contains "${hf_log_content}" "download primitive-ai/Qwen4-35B-A3B-NVFP4A16 --local-dir ${fast_fail_model_dir}" "--download-only with missing vllm still invokes hf download";
assert_exists "${fast_fail_model_dir}/.download-complete" "--download-only with missing vllm writes sentinel";

# Test 16: Error cases
echo "Test 16: bin/run-model --vllm error cases";

set +e;
output=$("${RUN_MODEL}" text --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects text --vllm with exit code 1";
assert_contains "${output}" "only supported for 'multi'" "Error for text --vllm explains only multi is supported";

set +e;
output=$("${RUN_MODEL}" transcription --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects transcription --vllm with exit code 1";
assert_contains "${output}" "only supported for 'multi'" "Error for transcription --vllm explains only multi is supported";

set +e;
output=$("${RUN_MODEL}" multi --vllm --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects multi --vllm --cli with exit code 1";
assert_contains "${output}" "--cli is not supported with --vllm" "Error explains --cli incompatibility with --vllm";

set +e;
output=$("${RUN_MODEL}" multi --download-only --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --download-only without --vllm with exit code 1";
assert_contains "${output}" "--download-only is only supported with --vllm" "Error explains --download-only requires --vllm";

set +e;
output=$("${RUN_MODEL}" multi --vllm -m /tmp/opencode/some-dir --download-only 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --download-only on local path with exit code 1";
assert_contains "${output}" "--download-only" "Error for --download-only on local path mentions --download-only";

set +e;
output=$(VLLM_BIN="${stub_vllm}" "${RUN_MODEL}" multi --vllm -m "${TEST_TMP_DIR}/does-not-exist-dir" 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects nonexistent local model directory with exit code 1";
assert_contains "${output}" "not found" "Error for missing local model directory mentions not found";

models_no_hf="${TEST_TMP_DIR}/models-no-hf";
set +e;
output=$(MODELS_DIR="${models_no_hf}" HF_BIN="/nonexistent/hf" VLLM_BIN="${stub_vllm}" "${RUN_MODEL}" multi --vllm 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Missing hf binary exits with code 1";
assert_contains "${output}" "bin/configure-python" "Missing hf binary error directs to bin/configure-python";

models_no_vllm="${TEST_TMP_DIR}/models-no-vllm";
mkdir -p "${models_no_vllm}/primitive-ai/Qwen4-35B-A3B-NVFP4A16";
touch "${models_no_vllm}/primitive-ai/Qwen4-35B-A3B-NVFP4A16/.download-complete";
set +e;
output=$(MODELS_DIR="${models_no_vllm}" VLLM_BIN="/nonexistent/vllm" "${RUN_MODEL}" multi --vllm 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Missing vllm binary exits with code 1";
assert_contains "${output}" "EXTENDED_BOOTSTRAP=true bin/configure-vllm" "Missing vllm binary error directs to EXTENDED_BOOTSTRAP=true bin/configure-vllm";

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
