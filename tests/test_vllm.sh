#!/usr/bin/env bash

set -e;

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)";
CONFIGURE_VLLM="${REPO_ROOT}/bin/configure-vllm";
RUN_MODEL="${REPO_ROOT}/bin/run-model";
BOOTSTRAP="${REPO_ROOT}/bin/bootstrap";
REQUIREMENTS="${REPO_ROOT}/requirements.txt";

unset JZALESKI_AI_TOOLS_API_KEY;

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

# Test 1b: .default-python-version is pinned to 3.12.16
echo "Test 1b: .default-python-version is pinned to 3.12.16";
default_py_ver="$(cat "${REPO_ROOT}/.default-python-version")";
assert_contains "${default_py_ver}" "3.12.16" ".default-python-version contains 3.12.16";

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
assert_contains "${output}" "VLLM_METAL_DIR" "Help mentions VLLM_METAL_DIR";
assert_contains "${output}" "macOS" "Help mentions macOS";

# Test 3b: bin/configure-vllm rejects unknown flag
echo "Test 3b: bin/configure-vllm unknown flag";
set +e;
output=$("${CONFIGURE_VLLM}" --no-such-flag 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects unknown flag with exit code 1";
assert_contains "${output}" "Unknown" "Prints unknown option error";

# Test 4: Darwin EXTENDED_BOOTSTRAP unset zero-side-effect skip
echo "Test 4: bin/configure-vllm Darwin EXTENDED_BOOTSTRAP unset skip";
darwin_home="${TEST_TMP_DIR}/darwin-home";
mkdir -p "${darwin_home}";
set +e;
output=$(HOME="${darwin_home}" EXTENDED_BOOTSTRAP="" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 "${CONFIGURE_VLLM}" 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 on Darwin when EXTENDED_BOOTSTRAP is unset";
assert_contains "${output}" "EXTENDED_BOOTSTRAP is not set" "Skip notice mentions EXTENDED_BOOTSTRAP is not set";
assert_not_exists "${darwin_home}/.bashrc" "Does not create .bashrc on Darwin";
assert_not_exists "${darwin_home}/.zshrc" "Does not create .zshrc on Darwin";
assert_not_exists "${darwin_home}/.local/share/vllm" "Does not create .local/share/vllm on Darwin";
assert_not_exists "${darwin_home}/.local/bin" "Does not create .local/bin on Darwin";
assert_not_exists "${darwin_home}/src/vllm-project" "Does not create src/vllm-project on Darwin";

# Test 4b: Darwin non-arm64 zero-side-effect skip
echo "Test 4b: bin/configure-vllm Darwin x86_64 zero-side-effect skip";
darwin_x86_home="${TEST_TMP_DIR}/darwin-x86-home";
mkdir -p "${darwin_x86_home}";
set +e;
output=$(HOME="${darwin_x86_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=x86_64 "${CONFIGURE_VLLM}" 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 on Darwin x86_64";
assert_contains "${output}" "Apple Silicon" "Skip notice mentions Apple Silicon";
assert_not_exists "${darwin_x86_home}/.bashrc" "Does not create .bashrc on Darwin x86_64";
assert_not_exists "${darwin_x86_home}/.zshrc" "Does not create .zshrc on Darwin x86_64";
assert_not_exists "${darwin_x86_home}/.local/share/vllm" "Does not create .local/share/vllm on Darwin x86_64";
assert_not_exists "${darwin_x86_home}/.local/bin" "Does not create .local/bin on Darwin x86_64";
assert_not_exists "${darwin_x86_home}/src/vllm-project" "Does not create src/vllm-project on Darwin x86_64";

# Test 4c: Unsupported OS zero-side-effect skip
echo "Test 4c: bin/configure-vllm unsupported OS zero-side-effect skip";
other_os_home="${TEST_TMP_DIR}/other-os-home";
mkdir -p "${other_os_home}";
set +e;
output=$(HOME="${other_os_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=FreeBSD "${CONFIGURE_VLLM}" 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 on unsupported OS";
assert_contains "${output}" "Linux" "Skip notice mentions Linux";
assert_contains "${output}" "macOS" "Skip notice mentions macOS";
assert_not_exists "${other_os_home}/.bashrc" "Does not create .bashrc on unsupported OS";
assert_not_exists "${other_os_home}/.zshrc" "Does not create .zshrc on unsupported OS";
assert_not_exists "${other_os_home}/.local/share/vllm" "Does not create .local/share/vllm on unsupported OS";
assert_not_exists "${other_os_home}/.local/bin" "Does not create .local/bin on unsupported OS";
assert_not_exists "${other_os_home}/src/vllm-project" "Does not create src/vllm-project on unsupported OS";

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

# Test 7f: Darwin arm64 --dry-run and VLLM_METAL_DIR normalization
echo "Test 7f: bin/configure-vllm Darwin arm64 --dry-run and VLLM_METAL_DIR normalization";
darwin_dry_home="${TEST_TMP_DIR}/darwin-dry-home";
mkdir -p "${darwin_dry_home}";
fake_py312="${TEST_TMP_DIR}/fake-python-3.12-arm64";
cat > "${fake_py312}" <<'EOF'
#!/usr/bin/env bash
echo "3 12 arm64"
EOF
chmod +x "${fake_py312}";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_NIGHTLY_INDEX_URL -u VLLM_VENV_DIR -u VLLM_METAL_DIR -u VLLM_METAL_REPO_URL -u VLLM_METAL_BRANCH -u VLLM_SKIP_METAL_BUILD \
  HOME="${darwin_dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 VLLM_PYTHON="${fake_py312}" \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Darwin arm64 --dry-run exits with code 0";
assert_contains "${output}" "vllm-metal" "Darwin --dry-run mentions vllm-metal";
assert_contains "${output}" "${darwin_dry_home}/src/vllm-project/vllm-metal" "Darwin --dry-run prints default VLLM_METAL_DIR";
assert_contains "${output}" "${darwin_dry_home}/.local/share/vllm/venv" "Darwin --dry-run prints default VLLM_VENV_DIR";
assert_contains "${output}" "${darwin_dry_home}/.local/bin/vllm" "Darwin --dry-run prints symlink destination";
assert_not_exists "${darwin_dry_home}/.bashrc" "Darwin --dry-run does not create .bashrc";
assert_not_exists "${darwin_dry_home}/.zshrc" "Darwin --dry-run does not create .zshrc";
assert_not_exists "${darwin_dry_home}/.local/share/vllm" "Darwin --dry-run does not create .local/share/vllm";
assert_not_exists "${darwin_dry_home}/.local/bin" "Darwin --dry-run does not create .local/bin";
assert_not_exists "${darwin_dry_home}/src/vllm-project" "Darwin --dry-run does not create src/vllm-project";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR \
  HOME="${darwin_dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 VLLM_PYTHON="${fake_py312}" VLLM_METAL_DIR="~/custom-vllm-metal" \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Darwin --dry-run with tilde VLLM_METAL_DIR exits with code 0";
assert_contains "${output}" "${darwin_dry_home}/custom-vllm-metal" "Expands tilde in VLLM_METAL_DIR";

set +e;
output=$(
  cd "${TEST_TMP_DIR}" && \
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR \
  HOME="${darwin_dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 VLLM_PYTHON="${fake_py312}" VLLM_METAL_DIR="rel-vllm-metal" \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Darwin --dry-run with relative VLLM_METAL_DIR exits with code 0";
assert_contains "${output}" "${TEST_TMP_DIR}/rel-vllm-metal" "Resolves relative VLLM_METAL_DIR to absolute path";

# Test 7g: Darwin Python version & arch validation (and Linux 3.14 still passes)
echo "Test 7g: bin/configure-vllm Darwin Python version and arch validation";
fake_py314="${TEST_TMP_DIR}/fake-python-3.14-arm64";
cat > "${fake_py314}" <<'EOF'
#!/usr/bin/env bash
echo "3 14 arm64"
EOF
chmod +x "${fake_py314}";

fake_py311="${TEST_TMP_DIR}/fake-python-3.11-arm64";
cat > "${fake_py311}" <<'EOF'
#!/usr/bin/env bash
echo "3 11 arm64"
EOF
chmod +x "${fake_py311}";

fake_py312_x86="${TEST_TMP_DIR}/fake-python-3.12-x86_64";
cat > "${fake_py312_x86}" <<'EOF'
#!/usr/bin/env bash
echo "3 12 x86_64"
EOF
chmod +x "${fake_py312_x86}";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR \
  HOME="${darwin_dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 VLLM_PYTHON="${fake_py314}" \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects Python 3.14 on Darwin with exit code 1";
assert_contains "${output}" ">= 3.12, < 3.14" "Python 3.14 error on Darwin mentions >= 3.12, < 3.14";
assert_contains "${output}" "bin/configure-python" "Python 3.14 error on Darwin directs to bin/configure-python";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR \
  HOME="${darwin_dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 VLLM_PYTHON="${fake_py311}" \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects Python 3.11 on Darwin with exit code 1";
assert_contains "${output}" ">= 3.12, < 3.14" "Python 3.11 error on Darwin mentions >= 3.12, < 3.14";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR \
  HOME="${darwin_dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 VLLM_PYTHON="${fake_py312_x86}" \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects x86_64 Python on Darwin arm64 with exit code 1";
assert_contains "${output}" "arm64" "Non-arm64 Python error mentions arm64";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR \
  HOME="${dry_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Linux VLLM_FORCE_CUDA=true VLLM_PYTHON="${fake_py314}" \
  "${CONFIGURE_VLLM}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Python 3.14 still passes on Linux --dry-run";

# Test 7h: Stubbed Darwin end-to-end source build + venv Python major.minor mismatch recreation
echo "Test 7h: bin/configure-vllm stubbed Darwin source build and venv mismatch recreation";
fake_metal_origin="${TEST_TMP_DIR}/fake-vllm-metal-origin";
mkdir -p "${fake_metal_origin}/.github" "${fake_metal_origin}/vllm_metal";
echo "v0.35.0" > "${fake_metal_origin}/.github/vllm-release-tag.commit";
echo "torch==2.16.0.dev20261130" > "${fake_metal_origin}/vllm_metal/requirements-torch.txt";
git -C "${fake_metal_origin}" init -b main >/dev/null 2>&1;
git -C "${fake_metal_origin}" config user.email "test@example.com";
git -C "${fake_metal_origin}" config user.name "Test User";
git -C "${fake_metal_origin}" add . >/dev/null 2>&1;
git -C "${fake_metal_origin}" commit -m "init" >/dev/null 2>&1;

stub_cmake_bin="${TEST_TMP_DIR}/stub-cmake-bin";
mkdir -p "${stub_cmake_bin}";
cat > "${stub_cmake_bin}/cmake" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "${stub_cmake_bin}/cmake";

fake_py312_builder="${TEST_TMP_DIR}/fake-python-3.12-builder";
cat > "${fake_py312_builder}" <<'EOF'
#!/usr/bin/env bash
set -e;
if [[ "${1:-}" == "-c" ]]; then
  echo "3 12 arm64";
  exit 0;
fi
if [[ "${1:-}" == "-m" && "${2:-}" == "venv" && -n "${3:-}" ]]; then
  venv_dir="${3}";
  mkdir -p "${venv_dir}/bin";
  echo "home = /usr/bin" > "${venv_dir}/pyvenv.cfg";
  cat > "${venv_dir}/bin/python" <<'PYEOF'
#!/usr/bin/env bash
echo "3 12"
PYEOF
  chmod +x "${venv_dir}/bin/python";
  cat > "${venv_dir}/bin/pip" <<'PIPEOF'
#!/usr/bin/env bash
echo "$*" >> "${STUB_PIP_LOG}"
PIPEOF
  chmod +x "${venv_dir}/bin/pip";
  cat > "${venv_dir}/bin/vllm" <<'VLLMEOF'
#!/usr/bin/env bash
echo "0.35.0-stub"
VLLMEOF
  chmod +x "${venv_dir}/bin/vllm";
  exit 0;
fi
echo "Unexpected fake_py312_builder args: $*" >&2;
exit 1;
EOF
chmod +x "${fake_py312_builder}";

e2e_home="${TEST_TMP_DIR}/darwin-e2e-home";
mkdir -p "${e2e_home}/.local/share/vllm/venv/bin";
echo "home = /usr/bin" > "${e2e_home}/.local/share/vllm/venv/pyvenv.cfg";
cat > "${e2e_home}/.local/share/vllm/venv/bin/python" <<'EOF'
#!/usr/bin/env bash
echo "3 14"
EOF
chmod +x "${e2e_home}/.local/share/vllm/venv/bin/python";
touch "${e2e_home}/.local/share/vllm/venv/STALE_314_MARKER";

pip_log="${TEST_TMP_DIR}/darwin-e2e-pip.log";
: > "${pip_log}";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR -u VLLM_METAL_DIR -u VLLM_METAL_BRANCH \
  PATH="${stub_cmake_bin}:${PATH}" \
  HOME="${e2e_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  VLLM_PYTHON="${fake_py312_builder}" VLLM_METAL_REPO_URL="file://${fake_metal_origin}" \
  VLLM_SKIP_METAL_BUILD=true STUB_PIP_LOG="${pip_log}" \
  "${CONFIGURE_VLLM}" 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Stubbed Darwin end-to-end build exits with code 0";
assert_contains "${output}" "3.14" "Output reports mismatched existing venv Python 3.14";
assert_contains "${output}" "3.12" "Output reports expected target Python 3.12";
assert_contains "${output}" "recreating" "Output reports recreating mismatched venv";
assert_not_exists "${e2e_home}/.local/share/vllm/venv/STALE_314_MARKER" "Stale 3.14 venv marker removed on recreation";
assert_exists "${e2e_home}/src/vllm-project/vllm-metal/.git" "Clones vllm-metal repository to default VLLM_METAL_DIR";

pip_log_content="$(cat "${pip_log}")";
expected_pip_1="install --upgrade pip";
expected_pip_2="install --upgrade https://github.com/vllm-project/vllm/releases/download/v0.35.0/vllm-0.35.0%2Bcpu-cp38-abi3-macosx_11_0_arm64.whl";
expected_pip_3="install --upgrade -e ${e2e_home}/src/vllm-project/vllm-metal[build]";
expected_pip_4="install --upgrade -r ${e2e_home}/src/vllm-project/vllm-metal/vllm_metal/requirements-torch.txt";

assert_contains "${pip_log_content}" "${expected_pip_1}" "pip upgrades pip";
assert_contains "${pip_log_content}" "${expected_pip_2}" "pip installs paired vLLM macOS arm64 core wheel";
assert_contains "${pip_log_content}" "${expected_pip_3}" "pip installs editable vllm-metal[build]";
assert_contains "${pip_log_content}" "${expected_pip_4}" "pip installs vllm_metal requirements-torch.txt";

line_pip_1="$(grep -nF -- "${expected_pip_1}" "${pip_log}" | head -n 1 | cut -d: -f1)";
line_pip_2="$(grep -nF -- "${expected_pip_2}" "${pip_log}" | head -n 1 | cut -d: -f1)";
line_pip_3="$(grep -nF -- "${expected_pip_3}" "${pip_log}" | head -n 1 | cut -d: -f1)";
line_pip_4="$(grep -nF -- "${expected_pip_4}" "${pip_log}" | head -n 1 | cut -d: -f1)";
line_pip_1="${line_pip_1:-0}";
line_pip_2="${line_pip_2:-0}";
line_pip_3="${line_pip_3:-0}";
line_pip_4="${line_pip_4:-0}";
if [[ "${line_pip_1}" -gt 0 && "${line_pip_2}" -gt "${line_pip_1}" && "${line_pip_3}" -gt "${line_pip_2}" && "${line_pip_4}" -gt "${line_pip_3}" ]]; then
  echo "  [PASS] pip installs execute in exact upstream order (1 < 2 < 3 < 4)";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected pip install order 1 < 2 < 3 < 4, got lines (${line_pip_1}, ${line_pip_2}, ${line_pip_3}, ${line_pip_4})";
  FAILED=$((FAILED + 1));
fi

assert_exists "${e2e_home}/.local/bin/vllm" "Installs ~/.local/bin/vllm symlink";
symlink_target="$(readlink "${e2e_home}/.local/bin/vllm" 2>/dev/null || echo "")";
if [[ "${symlink_target}" == "${e2e_home}/.local/share/vllm/venv/bin/vllm" ]]; then
  echo "  [PASS] ~/.local/bin/vllm points to venv/bin/vllm";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected ~/.local/bin/vllm -> '${e2e_home}/.local/share/vllm/venv/bin/vllm', got '${symlink_target}'";
  FAILED=$((FAILED + 1));
fi

# Re-run with matching 3.12 venv reuses it
: > "${pip_log}";
set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR -u VLLM_METAL_DIR -u VLLM_METAL_BRANCH \
  PATH="${stub_cmake_bin}:${PATH}" \
  HOME="${e2e_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  VLLM_PYTHON="${fake_py312_builder}" VLLM_METAL_REPO_URL="file://${fake_metal_origin}" \
  VLLM_SKIP_METAL_BUILD=true STUB_PIP_LOG="${pip_log}" \
  "${CONFIGURE_VLLM}" 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Re-run with matching 3.12 venv exits with code 0";
assert_contains "${output}" "Using existing vLLM virtual environment" "Re-run reuses existing matching 3.12 venv";

# Test 7h2: Broken bin/python symlink in existing venv triggers clean recreation
echo "Test 7h2: bin/configure-vllm recreates venv when bin/python symlink is broken";
broken_venv_home="${TEST_TMP_DIR}/darwin-broken-venv-home";
mkdir -p "${broken_venv_home}/.local/share/vllm/venv/bin";
echo "home = /usr/bin" > "${broken_venv_home}/.local/share/vllm/venv/pyvenv.cfg";
ln -s /nonexistent/pyenv/versions/3.14.3/bin/python "${broken_venv_home}/.local/share/vllm/venv/bin/python";
touch "${broken_venv_home}/.local/share/vllm/venv/BROKEN_VENV_MARKER";
broken_pip_log="${TEST_TMP_DIR}/darwin-broken-venv-pip.log";
: > "${broken_pip_log}";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR -u VLLM_METAL_DIR -u VLLM_METAL_BRANCH \
  PATH="${stub_cmake_bin}:${PATH}" \
  HOME="${broken_venv_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  VLLM_PYTHON="${fake_py312_builder}" VLLM_METAL_REPO_URL="file://${fake_metal_origin}" \
  VLLM_SKIP_METAL_BUILD=true STUB_PIP_LOG="${broken_pip_log}" \
  "${CONFIGURE_VLLM}" 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Broken venv symlink run exits with code 0";
assert_contains "${output}" "recreating" "Output reports recreating broken venv";
assert_not_exists "${broken_venv_home}/.local/share/vllm/venv/BROKEN_VENV_MARKER" "Broken venv marker removed on recreation";
assert_exists "${broken_venv_home}/.local/share/vllm/venv/bin/python" "Recreated venv bin/python exists";
if [[ -x "${broken_venv_home}/.local/share/vllm/venv/bin/python" ]]; then
  echo "  [PASS] Recreated venv bin/python is executable";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Recreated venv bin/python is not executable";
  FAILED=$((FAILED + 1));
fi
assert_exists "${broken_venv_home}/.local/bin/vllm" "Installs ~/.local/bin/vllm symlink after broken venv recreation";
broken_symlink_target="$(readlink "${broken_venv_home}/.local/bin/vllm" 2>/dev/null || echo "")";
if [[ "${broken_symlink_target}" == "${broken_venv_home}/.local/share/vllm/venv/bin/vllm" ]]; then
  echo "  [PASS] ~/.local/bin/vllm points to recreated venv/bin/vllm";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected ~/.local/bin/vllm -> '${broken_venv_home}/.local/share/vllm/venv/bin/vllm', got '${broken_symlink_target}'";
  FAILED=$((FAILED + 1));
fi

# Test 7h3: ensure_venv refuses to delete non-venv directory or unsafe paths (~, /)
echo "Test 7h3: bin/configure-vllm refuses to delete non-venv directory or unsafe VLLM_VENV_DIR";
guard_home="${TEST_TMP_DIR}/darwin-guard-home";
non_venv_dir="${TEST_TMP_DIR}/darwin-non-venv-dir";
mkdir -p "${guard_home}" "${non_venv_dir}";
touch "${non_venv_dir}/KEEP_ME.txt" "${guard_home}/HOME_SENTINEL.txt";
guard_err="${TEST_TMP_DIR}/darwin-guard.err";
guard_pip_log="${TEST_TMP_DIR}/darwin-guard-pip.log";
: > "${guard_pip_log}";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_METAL_DIR -u VLLM_METAL_BRANCH \
  PATH="${stub_cmake_bin}:${PATH}" \
  HOME="${guard_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  VLLM_PYTHON="${fake_py312_builder}" VLLM_METAL_REPO_URL="file://${fake_metal_origin}" \
  VLLM_VENV_DIR="${non_venv_dir}" VLLM_SKIP_METAL_BUILD=true STUB_PIP_LOG="${guard_pip_log}" \
  "${CONFIGURE_VLLM}" 2>"${guard_err}"
);
status=$?;
set -e;
guard_stderr="$(cat "${guard_err}")";
assert_exit_code 1 "${status}" "Refuses non-empty non-venv VLLM_VENV_DIR with exit code 1";
assert_contains "${guard_stderr}" "virtual environment" "Stderr explains VLLM_VENV_DIR is not a virtual environment";
assert_exists "${non_venv_dir}/KEEP_ME.txt" "Preserves sentinel file inside non-venv directory";

guard_home_err="${TEST_TMP_DIR}/darwin-guard-home.err";
set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_METAL_DIR -u VLLM_METAL_BRANCH \
  PATH="${stub_cmake_bin}:${PATH}" \
  HOME="${guard_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  VLLM_PYTHON="${fake_py312_builder}" VLLM_METAL_REPO_URL="file://${fake_metal_origin}" \
  VLLM_VENV_DIR="~" VLLM_SKIP_METAL_BUILD=true STUB_PIP_LOG="${guard_pip_log}" \
  "${CONFIGURE_VLLM}" 2>"${guard_home_err}"
);
status=$?;
set -e;
guard_home_stderr="$(cat "${guard_home_err}")";
assert_exit_code 1 "${status}" "Refuses VLLM_VENV_DIR='~' with exit code 1";
assert_contains "${guard_home_stderr}" "VLLM_VENV_DIR" "Stderr mentions unsafe VLLM_VENV_DIR for '~'";
assert_exists "${guard_home}/HOME_SENTINEL.txt" "Preserves sentinel file inside HOME when VLLM_VENV_DIR='~'";

guard_root_err="${TEST_TMP_DIR}/darwin-guard-root.err";
set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_METAL_DIR -u VLLM_METAL_BRANCH \
  PATH="${stub_cmake_bin}:${PATH}" \
  HOME="${guard_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  VLLM_PYTHON="${fake_py312_builder}" VLLM_METAL_REPO_URL="file://${fake_metal_origin}" \
  VLLM_VENV_DIR="/" VLLM_SKIP_METAL_BUILD=true STUB_PIP_LOG="${guard_pip_log}" \
  "${CONFIGURE_VLLM}" 2>"${guard_root_err}"
);
status=$?;
set -e;
guard_root_stderr="$(cat "${guard_root_err}")";
assert_exit_code 1 "${status}" "Refuses VLLM_VENV_DIR='/' with exit code 1";
assert_contains "${guard_root_stderr}" "VLLM_VENV_DIR" "Stderr mentions unsafe VLLM_VENV_DIR for '/'";

# Test 7i: Malformed .github/vllm-release-tag.commit fails fast
echo "Test 7i: bin/configure-vllm fails fast on malformed vllm-release-tag.commit";
bad_tag_origin="${TEST_TMP_DIR}/fake-vllm-metal-bad-tag";
mkdir -p "${bad_tag_origin}/.github";
echo "not-a-valid-tag" > "${bad_tag_origin}/.github/vllm-release-tag.commit";
git -C "${bad_tag_origin}" init -b main >/dev/null 2>&1;
git -C "${bad_tag_origin}" config user.email "test@example.com";
git -C "${bad_tag_origin}" config user.name "Test User";
git -C "${bad_tag_origin}" add . >/dev/null 2>&1;
git -C "${bad_tag_origin}" commit -m "bad tag" >/dev/null 2>&1;

bad_tag_home="${TEST_TMP_DIR}/darwin-bad-tag-home";
mkdir -p "${bad_tag_home}";
bad_tag_err="${TEST_TMP_DIR}/darwin-bad-tag.err";
bad_tag_pip_log="${TEST_TMP_DIR}/darwin-bad-tag-pip.log";
: > "${bad_tag_pip_log}";

set +e;
output=$(
  env -u VLLM_WHEEL_URL -u VLLM_VERSION -u VLLM_USE_NIGHTLY -u VLLM_VENV_DIR -u VLLM_METAL_DIR -u VLLM_METAL_BRANCH \
  PATH="${stub_cmake_bin}:${PATH}" \
  HOME="${bad_tag_home}" EXTENDED_BOOTSTRAP=true VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  VLLM_PYTHON="${fake_py312_builder}" VLLM_METAL_REPO_URL="file://${bad_tag_origin}" \
  VLLM_SKIP_METAL_BUILD=true STUB_PIP_LOG="${bad_tag_pip_log}" \
  "${CONFIGURE_VLLM}" 2>"${bad_tag_err}"
);
status=$?;
set -e;
stderr_out="$(cat "${bad_tag_err}")";
bad_tag_pip_content="$(cat "${bad_tag_pip_log}")";
assert_exit_code 1 "${status}" "Malformed vllm-release-tag.commit exits with code 1";
assert_contains "${stderr_out}" "vllm-release-tag.commit" "Stderr mentions vllm-release-tag.commit";
assert_contains "${stderr_out}" "VLLM_WHEEL_URL" "Stderr mentions VLLM_WHEEL_URL override";
assert_not_contains "${bad_tag_pip_content}" "not-a-valid-tag" "pip log does not contain malformed tag";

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
# Section 2: bin/run-model medium --vllm & lib/run-model-*.sh modular backends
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

# Test 9b: Modular backend runner scripts exist under lib/
echo "Test 9b: Modular backend scripts exist under lib/";
assert_exists "${REPO_ROOT}/lib/run-model-llama-dot-cpp.sh" "lib/run-model-llama-dot-cpp.sh exists";
assert_exists "${REPO_ROOT}/lib/run-model-vllm.sh" "lib/run-model-vllm.sh exists";
assert_exists "${REPO_ROOT}/lib/run-model-whisper.sh" "lib/run-model-whisper.sh exists";

# Test 10: bin/run-model medium --vllm --dry-run defaults (Linux/CUDA)
echo "Test 10: bin/run-model medium --vllm --dry-run defaults (Linux/CUDA)";
default_models_dir="${TEST_TMP_DIR}/default-models";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S -u VLLM_TOOL_CALL_PARSER -u VLLM_REASONING_PARSER -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${default_models_dir}" VLLM_UNAME_S=Linux \
  "${RUN_MODEL}" medium --vllm --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0";
assert_contains "${output}" "VLLM_USE_RUST_FRONTEND=1" "Sets VLLM_USE_RUST_FRONTEND=1";
assert_contains "${output}" "VLLM_ENGINE_READY_TIMEOUT_S=1800" "Sets VLLM_ENGINE_READY_TIMEOUT_S=1800";
assert_contains "${output}" "serve" "Invokes vllm serve";
assert_contains "${output}" "${default_models_dir}/Qwen/Qwen4-35B-A3B-FP8" "Uses default FP8 HF model path under MODELS_DIR";
assert_contains "${output}" "--served-model-name jzaleski/medium" "Serves under alias jzaleski/medium";
assert_contains "${output}" "--host 127.0.0.1" "Defaults to host 127.0.0.1";
assert_contains "${output}" "--port 8080" "Defaults to port 8080";
assert_contains "${output}" "--trust-remote-code" "Includes --trust-remote-code";
assert_contains "${output}" "--enable-prefix-caching" "Includes --enable-prefix-caching";
assert_contains "${output}" "--tensor-parallel-size 1" "Includes --tensor-parallel-size 1";
assert_contains "${output}" "--max-model-len 65536" "Defaults --max-model-len to 65536";
assert_contains "${output}" "--disable-flashinfer-autotune" "Includes --disable-flashinfer-autotune";
assert_contains "${output}" "--kv-cache-dtype nvfp4" "Includes --kv-cache-dtype nvfp4";
assert_contains "${output}" "--attention-config.indexer_kv_dtype fp8" "Includes --attention-config.indexer_kv_dtype fp8";
assert_contains "${output}" "--gpu-memory-utilization 0.75" "Defaults --gpu-memory-utilization to 0.75 on Linux";
assert_not_contains "${output}" "--quantization-config" "FP8 default omits NVFP4A16 --quantization-config override";
assert_contains "${output}" "--enable-auto-tool-choice" "Includes --enable-auto-tool-choice";
assert_contains "${output}" "--tool-call-parser qwen4" "Includes --tool-call-parser qwen4";
assert_contains "${output}" "--reasoning-parser qwen4" "Includes --reasoning-parser qwen4";
assert_contains "${output}" '"method":"mtp"' "Includes MTP speculative method";
assert_contains "${output}" '"num_speculative_tokens":3' "Includes 3 speculative tokens by default";
assert_contains "${output}" '"index_share_for_mtp_iteration":true' "Includes index_share_for_mtp_iteration";

# Test 10b: bin/run-model medium --vllm --dry-run defaults (Darwin arm64 / vllm-metal)
echo "Test 10b: bin/run-model medium --vllm --dry-run defaults (Darwin arm64)";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S -u VLLM_TOOL_CALL_PARSER -u VLLM_REASONING_PARSER -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${default_models_dir}" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --vllm --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Darwin arm64 --dry-run exits with code 0";
assert_contains "${output}" "VLLM_ENGINE_READY_TIMEOUT_S=1800" "Darwin sets VLLM_ENGINE_READY_TIMEOUT_S=1800";
assert_contains "${output}" "serve ${default_models_dir}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp" "Darwin serves mlx-community/Qwen4-35B-A3B-oQ4e-mtp under MODELS_DIR";
assert_contains "${output}" "--served-model-name jzaleski/medium" "Darwin serves under alias jzaleski/medium";
assert_contains "${output}" "--host 127.0.0.1" "Darwin defaults to host 127.0.0.1";
assert_contains "${output}" "--port 8080" "Darwin defaults to port 8080";
assert_contains "${output}" "--trust-remote-code" "Darwin includes --trust-remote-code";
assert_contains "${output}" "--tensor-parallel-size 1" "Darwin includes --tensor-parallel-size 1";
assert_contains "${output}" "--max-model-len 65536" "Darwin defaults --max-model-len to 65536";
assert_contains "${output}" "--gpu-memory-utilization 0.60" "Darwin defaults --gpu-memory-utilization to 0.60";
assert_contains "${output}" "--enable-auto-tool-choice" "Darwin includes --enable-auto-tool-choice";
assert_contains "${output}" "--tool-call-parser qwen3_coder" "Darwin defaults --tool-call-parser to qwen3_coder";
assert_contains "${output}" "--reasoning-parser qwen3" "Darwin defaults --reasoning-parser to qwen3";
assert_contains "${output}" "--chat-template ${default_models_dir}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp/tokenizer-compat/chat_template.jinja" "Darwin sets default --chat-template inside checkpoint dir";
assert_not_contains "${output}" "VLLM_USE_RUST_FRONTEND=" "Darwin does not set VLLM_USE_RUST_FRONTEND by default";
assert_not_contains "${output}" "--enable-prefix-caching" "Darwin omits --enable-prefix-caching";
assert_not_contains "${output}" "--disable-flashinfer-autotune" "Darwin omits --disable-flashinfer-autotune";
assert_not_contains "${output}" "--kv-cache-dtype nvfp4" "Darwin omits --kv-cache-dtype nvfp4";
assert_not_contains "${output}" "--attention-config.indexer_kv_dtype" "Darwin omits --attention-config.indexer_kv_dtype";
assert_not_contains "${output}" "--quantization-config" "Darwin omits --quantization-config";
assert_not_contains "${output}" "--speculative-config" "Darwin omits --speculative-config";

# Test 10c: explicit -m primitive-ai/Qwen4-35B-A3B-NVFP4A16 retains lm_head quantization-config (Linux)
echo "Test 10c: bin/run-model medium --vllm -m primitive-ai/Qwen4-35B-A3B-NVFP4A16 (Linux)";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL \
  MODELS_DIR="${default_models_dir}" VLLM_UNAME_S=Linux \
  "${RUN_MODEL}" medium --vllm -m primitive-ai/Qwen4-35B-A3B-NVFP4A16 --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "NVFP4A16 override --dry-run exits with code 0";
assert_contains "${output}" "${default_models_dir}/primitive-ai/Qwen4-35B-A3B-NVFP4A16" "Uses NVFP4A16 model path";
assert_contains "${output}" "--quantization-config" "Includes --quantization-config for NVFP4A16";
assert_contains "${output}" '"*lm_head":{"weight":"int4_per_group_32_asym"}' "Quantizes shared lm_head for NVFP4A16";
assert_contains "${output}" "--kv-cache-dtype nvfp4" "Includes --kv-cache-dtype nvfp4 for NVFP4A16";
assert_contains "${output}" "--speculative-config" "Includes MTP --speculative-config for NVFP4A16";

# Test 10d: custom -m custom-org/Qwen4-custom omits NVFP4/FP8/MTP checkpoint-specific flags (Linux)
echo "Test 10d: bin/run-model medium --vllm -m custom-org/Qwen4-custom (Linux)";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL \
  MODELS_DIR="${default_models_dir}" VLLM_UNAME_S=Linux \
  "${RUN_MODEL}" medium --vllm -m custom-org/Qwen4-custom --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Custom Linux model override --dry-run exits with code 0";
assert_contains "${output}" "${default_models_dir}/custom-org/Qwen4-custom" "Uses custom Linux HF model path";
assert_contains "${output}" "--enable-prefix-caching" "Custom Linux model includes --enable-prefix-caching";
assert_contains "${output}" "--tensor-parallel-size 1" "Custom Linux model includes --tensor-parallel-size 1";
assert_contains "${output}" "--max-model-len 65536" "Custom Linux model includes --max-model-len";
assert_contains "${output}" "--gpu-memory-utilization 0.75" "Custom Linux model uses 0.75 gpu-memory-utilization";
assert_contains "${output}" "--tool-call-parser qwen4" "Custom Linux model includes --tool-call-parser";
assert_contains "${output}" "--reasoning-parser qwen4" "Custom Linux model includes --reasoning-parser";
assert_not_contains "${output}" "--quantization-config" "Custom Linux model omits NVFP4A16 --quantization-config";
assert_not_contains "${output}" "--kv-cache-dtype nvfp4" "Custom Linux model omits --kv-cache-dtype nvfp4";
assert_not_contains "${output}" "--speculative-config" "Custom Linux model omits Qwen4 MTP --speculative-config";
assert_not_contains "${output}" "--disable-flashinfer-autotune" "Custom Linux model omits --disable-flashinfer-autotune";
assert_not_contains "${output}" "--attention-config.indexer_kv_dtype" "Custom Linux model omits --attention-config.indexer_kv_dtype";

# Test 11: Dual-stack HOST normalization under --vllm (Linux)
echo "Test 11: bin/run-model medium --vllm dual-stack HOST normalization (Linux)";
stderr_file="${TEST_TMP_DIR}/dualstack1.err";
set +e;
output=$(HOST="0.0.0.0,::" VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm --no-auth --dry-run 2>"${stderr_file}");
status=$?;
set -e;
stderr_out="$(cat "${stderr_file}")";
assert_exit_code 0 "${status}" "HOST='0.0.0.0,::' exits with code 0";
assert_contains "${output}" "--host ::" "Normalizes HOST='0.0.0.0,::' to --host ::";
assert_not_contains "${output}" "--host 0.0.0.0,::" "Does not pass comma-separated host 0.0.0.0,:: to vllm";
assert_contains "${stderr_out}" "normalizing HOST='0.0.0.0,::' to '::'" "Logs normalization notice to stderr for 0.0.0.0,::";

stderr_file2="${TEST_TMP_DIR}/dualstack2.err";
set +e;
output=$(HOST="::,0.0.0.0" VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm --no-auth --dry-run 2>"${stderr_file2}");
status=$?;
set -e;
stderr_out2="$(cat "${stderr_file2}")";
assert_exit_code 0 "${status}" "HOST='::,0.0.0.0' exits with code 0";
assert_contains "${output}" "--host ::" "Normalizes HOST='::,0.0.0.0' to --host ::";
assert_not_contains "${output}" "--host ::,0.0.0.0" "Does not pass comma-separated host ::,0.0.0.0 to vllm";
assert_contains "${stderr_out2}" "normalizing HOST='::,0.0.0.0' to '::'" "Logs normalization notice to stderr for ::,0.0.0.0";

# Test 11b: Dual-stack HOST normalization under --vllm (Darwin arm64)
echo "Test 11b: bin/run-model medium --vllm dual-stack HOST normalization (Darwin arm64)";
stderr_file_darwin="${TEST_TMP_DIR}/dualstack-darwin.err";
set +e;
output=$(HOST="0.0.0.0,::" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 "${RUN_MODEL}" medium --vllm --no-auth --dry-run 2>"${stderr_file_darwin}");
status=$?;
set -e;
stderr_out_darwin="$(cat "${stderr_file_darwin}")";
assert_exit_code 0 "${status}" "Darwin HOST='0.0.0.0,::' exits with code 0";
assert_contains "${output}" "--host ::" "Darwin normalizes HOST='0.0.0.0,::' to --host ::";
assert_not_contains "${output}" "--host 0.0.0.0,::" "Darwin does not pass comma-separated host 0.0.0.0,:: to vllm";
assert_contains "${stderr_out_darwin}" "normalizing HOST='0.0.0.0,::' to '::'" "Darwin logs normalization notice to stderr";

# Test 12: CLI overrides (-q accepted/ignored, -p, -c, --gpu-memory-utilization, extra args) (Linux)
echo "Test 12: bin/run-model medium --vllm CLI overrides (Linux)";
set +e;
output=$(VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm -q 6 -p 8081 -c 262144 --gpu-memory-utilization 0.80 --dry-run -- --language-model-only 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "CLI overrides exit with code 0 (including ignored -q 6)";
assert_contains "${output}" "--port 8081" "Overrides port to 8081";
assert_contains "${output}" "--max-model-len 262144" "Overrides max-model-len to 262144";
assert_contains "${output}" "--gpu-memory-utilization 0.80" "Overrides gpu-memory-utilization to 0.80";
assert_contains "${output}" "--language-model-only" "Passes through extra args after --";

set +e;
output=$(VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm --draft-max 2 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--draft-max 2 exits with code 0";
assert_contains "${output}" '"num_speculative_tokens":2' "Overrides MTP num_speculative_tokens via --draft-max 2";

set +e;
output=$(VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm --no-speculative --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--no-speculative exits with code 0";
assert_not_contains "${output}" "--speculative-config" "Omits --speculative-config when --no-speculative is passed";

set +e;
output=$(VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm --draft-max abc --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects non-integer --draft-max under --vllm";
assert_contains "${output}" "--draft-max" "Error mentions --draft-max";

# Test 12b: Equals-style CLI overrides (--gpu-memory-utilization=..., -c=...) (Linux)
echo "Test 12b: bin/run-model medium --vllm equals-style CLI overrides (Linux)";
set +e;
output=$(VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm -c=131072 --gpu-memory-utilization=0.82 --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Equals-style overrides exit with code 0";
assert_contains "${output}" "--max-model-len 131072" "Parses -c=131072";
assert_contains "${output}" "--gpu-memory-utilization 0.82" "Parses --gpu-memory-utilization=0.82";

# Test 12c: Darwin CLI/env overrides + JSON/spaces in -- <extra args>
echo "Test 12c: bin/run-model medium --vllm Darwin CLI/env overrides and argv quoting";
darwin_override_home="${TEST_TMP_DIR}/darwin-override-home";
mkdir -p "${darwin_override_home}";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_ENGINE_READY_TIMEOUT_S \
  HOME="${darwin_override_home}" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  VLLM_TOOL_CALL_PARSER=qwen4 VLLM_REASONING_PARSER=qwen4 \
  VLLM_CHAT_TEMPLATE="~/custom.jinja" VLLM_USE_RUST_FRONTEND=1 \
  "${RUN_MODEL}" medium --vllm -p 8082 -c 131072 --gpu-memory-utilization 0.55 --dry-run \
    -- --additional-config '{"kv_offload": false}' --max-num-seqs 4 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Darwin CLI/env overrides --dry-run exits with code 0";
assert_contains "${output}" "VLLM_USE_RUST_FRONTEND=1" "Darwin forwards explicit VLLM_USE_RUST_FRONTEND=1";
assert_contains "${output}" "--port 8082" "Darwin overrides port to 8082";
assert_contains "${output}" "--max-model-len 131072" "Darwin overrides max-model-len to 131072";
assert_contains "${output}" "--gpu-memory-utilization 0.55" "Darwin overrides gpu-memory-utilization to 0.55";
assert_contains "${output}" "--tool-call-parser qwen4" "Darwin respects VLLM_TOOL_CALL_PARSER=qwen4";
assert_contains "${output}" "--reasoning-parser qwen4" "Darwin respects VLLM_REASONING_PARSER=qwen4";
assert_contains "${output}" "--chat-template ${darwin_override_home}/custom.jinja" "Darwin expands tilde in VLLM_CHAT_TEMPLATE";
assert_contains "${output}" '--additional-config {"kv_offload": false}' "Darwin passes JSON extra arg";
assert_contains "${output}" "--max-num-seqs 4" "Darwin passes --max-num-seqs 4";

# Stubbed exec argv-quoting verification (ensures JSON arg with spaces is not word-split)
argv_stub_vllm="${TEST_TMP_DIR}/stub-vllm-argv";
argv_log="${TEST_TMP_DIR}/stub-vllm-argv.log";
cat > "${argv_stub_vllm}" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${STUB_ARGV_LOG}"
EOF
chmod +x "${argv_stub_vllm}";
darwin_argv_model_dir="${TEST_TMP_DIR}/darwin-argv-model";
mkdir -p "${darwin_argv_model_dir}";
: > "${argv_log}";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S -u VLLM_TOOL_CALL_PARSER -u VLLM_REASONING_PARSER -u VLLM_CHAT_TEMPLATE \
  HOME="${darwin_override_home}" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  VLLM_BIN="${argv_stub_vllm}" STUB_ARGV_LOG="${argv_log}" \
  "${RUN_MODEL}" medium --vllm -m "${darwin_argv_model_dir}" \
    -- --additional-config '{"kv_offload": false}' --max-num-seqs 4 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Stubbed Darwin exec with JSON extra arg exits with code 0";
if grep -qxF -- "--additional-config" "${argv_log}" && grep -qxF -- '{"kv_offload": false}' "${argv_log}"; then
  echo "  [PASS] JSON extra arg with spaces arrives as two intact argv elements";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] JSON extra arg was word-split; argv lines:";
  cat "${argv_log}";
  FAILED=$((FAILED + 1));
fi

# Test 13: Environment variable overrides (Linux)
echo "Test 13: bin/run-model medium --vllm environment overrides (Linux)";
set +e;
output=$(
  CTX_SIZE=131072 GPU_MEMORY_UTILIZATION=0.70 PORT=8089 HOST=0.0.0.0 VLLM_UNAME_S=Linux \
  "${RUN_MODEL}" medium --vllm --no-auth --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Env overrides exit with code 0";
assert_contains "${output}" "--max-model-len 131072" "Respects CTX_SIZE env var";
assert_contains "${output}" "--gpu-memory-utilization 0.70" "Respects GPU_MEMORY_UTILIZATION env var";
assert_contains "${output}" "--port 8089" "Respects PORT env var";
assert_contains "${output}" "--host 0.0.0.0" "Respects HOST env var";

# Test 14: Local directory model path (Linux)
echo "Test 14: bin/run-model medium --vllm local directory model path (Linux)";
local_models_root="${TEST_TMP_DIR}/models-root";
set +e;
output=$(MODELS_DIR="${local_models_root}" VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm -m /tmp/opencode/local-model --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Local model path exits with code 0";
assert_contains "${output}" "serve /tmp/opencode/local-model" "Passes local model path directly to vllm serve";
assert_not_contains "${output}" "${local_models_root}" "Does not prefix local path with MODELS_DIR";

set +e;
output=$(HOME="/tmp/opencode/fake-home" MODELS_DIR="${local_models_root}" VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm -m "~/my-qwen4" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Tilde local model path exits with code 0";
assert_contains "${output}" "serve /tmp/opencode/fake-home/my-qwen4" "Expands leading ~ in local model path";
assert_not_contains "${output}" "${local_models_root}" "Does not prefix tilde path with MODELS_DIR";

# Test 14b: Darwin custom -m model override chat-template behavior
echo "Test 14b: bin/run-model medium --vllm Darwin custom -m chat-template behavior";
set +e;
output=$(
  env -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${local_models_root}" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --vllm -m mlx-community/Qwen3.5-35B-A3B-4bit --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Darwin custom HF model override exits with code 0";
assert_contains "${output}" "serve ${local_models_root}/mlx-community/Qwen3.5-35B-A3B-4bit" "Darwin prefixes custom HF repo with MODELS_DIR";
assert_not_contains "${output}" "--chat-template" "Darwin custom HF model does not force Qwen4 --chat-template";

custom_local_dir="${TEST_TMP_DIR}/custom-local-with-tpl";
mkdir -p "${custom_local_dir}";
echo "{{ messages }}" > "${custom_local_dir}/chat_template.jinja";
set +e;
output=$(
  env -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${local_models_root}" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --vllm -m "${custom_local_dir}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Darwin custom local dir with chat_template.jinja exits with code 0";
assert_contains "${output}" "--chat-template ${custom_local_dir}/chat_template.jinja" "Darwin auto-detects chat_template.jinja in custom local dir";

custom_local_dir_no_tpl="${TEST_TMP_DIR}/custom-local-no-tpl";
mkdir -p "${custom_local_dir_no_tpl}";
set +e;
output=$(
  env -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${local_models_root}" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --vllm -m "${custom_local_dir_no_tpl}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Darwin custom local dir without template exits with code 0";
assert_not_contains "${output}" "--chat-template" "Darwin omits --chat-template when custom local dir has no template";

# Test 15: Stubbed hf & vllm download/sentinel lifecycle
echo "Test 15: bin/run-model medium --vllm stubbed hf & vllm lifecycle";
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
target_file="";
args=("$@");
if [[ "${#args[@]}" -ge 3 && "${args[0]}" == "download" && "${args[2]}" != -* ]]; then
  target_file="${args[2]}";
fi
for ((i=0; i<${#args[@]}; i++)); do
  if [[ "${args[$i]}" == "--local-dir" ]]; then
    local_dir="${args[$((i+1))]}";
  fi
done
if [[ -n "${target_file}" ]]; then
  if [[ "${STUB_HF_FAIL:-0}" == "1" || "${STUB_HF_FAIL_ON_FILE:-0}" == "1" ]]; then
    echo "Simulated hf download failure" >&2;
    exit 1;
  fi
  if [[ -n "${local_dir}" ]]; then
    mkdir -p "$(dirname "${local_dir}/${target_file}")";
    echo "{{ messages }}" > "${local_dir}/${target_file}";
  fi
  exit 0;
fi
if [[ -n "${local_dir}" ]]; then
  mkdir -p "${local_dir}";
  echo '{"model_type":"qwen4_moe"}' > "${local_dir}/config.json";
  if [[ "${STUB_HF_WRITE_CHAT_TEMPLATE:-0}" == "1" ]]; then
    echo "{{ messages }}" > "${local_dir}/chat_template.jinja";
  fi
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

# 15a: First run (no sentinel) downloads via hf, writes sentinel, then execs vllm (Linux)
models_life="${TEST_TMP_DIR}/models-lifecycle";
expected_model_dir="${models_life}/Qwen/Qwen4-35B-A3B-FP8";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S \
  MODELS_DIR="${models_life}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" VLLM_UNAME_S=Linux \
  STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" medium --vllm 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "First run exits with code 0";
assert_contains "${hf_log_content}" "download Qwen/Qwen4-35B-A3B-FP8 --local-dir ${expected_model_dir}" "First run invokes hf download with --local-dir";
assert_exists "${expected_model_dir}/.download-complete" "First run writes .download-complete sentinel";
assert_contains "${vllm_log_content}" "serve ${expected_model_dir}" "First run invokes vllm serve with downloaded model dir";
assert_contains "${vllm_log_content}" "VLLM_USE_RUST_FRONTEND=1" "First run exports VLLM_USE_RUST_FRONTEND=1 to vllm";
assert_contains "${vllm_log_content}" "VLLM_ENGINE_READY_TIMEOUT_S=1800" "First run exports VLLM_ENGINE_READY_TIMEOUT_S=1800 to vllm";

# 15b: Second run (sentinel exists) skips hf and invokes vllm directly (Linux)
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S \
  MODELS_DIR="${models_life}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" VLLM_UNAME_S=Linux \
  STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" medium --vllm 2>&1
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

# 15c: Failed hf download exits non-zero, leaves partial config.json, does NOT write sentinel, does NOT launch vllm (Linux)
models_fail="${TEST_TMP_DIR}/models-fail";
fail_model_dir="${models_fail}/Qwen/Qwen4-35B-A3B-FP8";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  MODELS_DIR="${models_fail}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" VLLM_UNAME_S=Linux \
  STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" STUB_HF_FAIL=1 \
  "${RUN_MODEL}" medium --vllm 2>&1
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

# 15d: --download-only downloads, writes sentinel, exits 0, and does NOT invoke vllm (Linux)
models_dl_only="${TEST_TMP_DIR}/models-dl-only";
dl_only_model_dir="${models_dl_only}/Qwen/Qwen4-35B-A3B-FP8";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  MODELS_DIR="${models_dl_only}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" VLLM_UNAME_S=Linux \
  STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" medium --vllm --download-only 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "--download-only exits with code 0";
assert_contains "${hf_log_content}" "download Qwen/Qwen4-35B-A3B-FP8 --local-dir ${dl_only_model_dir}" "--download-only invokes hf download";
assert_exists "${dl_only_model_dir}/.download-complete" "--download-only creates .download-complete sentinel";
if [[ -z "${vllm_log_content}" ]]; then
  echo "  [PASS] --download-only does not invoke vllm";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] --download-only unexpectedly invoked vllm: '${vllm_log_content}'";
  FAILED=$((FAILED + 1));
fi

# 15e: Missing vllm fails fast BEFORE hf download when sentinel is absent; --download-only still works (Linux)
models_fast_fail="${TEST_TMP_DIR}/models-fast-fail";
fast_fail_model_dir="${models_fast_fail}/Qwen/Qwen4-35B-A3B-FP8";
: > "${hf_log}";
set +e;
output=$(
  MODELS_DIR="${models_fast_fail}" HF_BIN="${stub_hf}" VLLM_BIN="/nonexistent/vllm" VLLM_UNAME_S=Linux \
  STUB_HF_LOG="${hf_log}" \
  "${RUN_MODEL}" medium --vllm 2>&1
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
  MODELS_DIR="${models_fast_fail}" HF_BIN="${stub_hf}" VLLM_BIN="/nonexistent/vllm" VLLM_UNAME_S=Linux \
  STUB_HF_LOG="${hf_log}" \
  "${RUN_MODEL}" medium --vllm --download-only 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
assert_exit_code 0 "${status}" "--download-only succeeds even when vllm binary is missing";
assert_contains "${hf_log_content}" "download Qwen/Qwen4-35B-A3B-FP8 --local-dir ${fast_fail_model_dir}" "--download-only with missing vllm still invokes hf download";
assert_exists "${fast_fail_model_dir}/.download-complete" "--download-only with missing vllm writes sentinel";

# 15f: Darwin stubbed hf two-step download, sentinel, --download-only, and second-run skip
echo "Test 15f: bin/run-model medium --vllm Darwin two-step hf download, sentinel, and --download-only";
darwin_models_life="${TEST_TMP_DIR}/darwin-models-lifecycle";
darwin_expected_dir="${darwin_models_life}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
darwin_expected_tpl="${darwin_expected_dir}/tokenizer-compat/chat_template.jinja";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S -u VLLM_TOOL_CALL_PARSER -u VLLM_REASONING_PARSER -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${darwin_models_life}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" medium --vllm 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "Darwin first run exits with code 0";
assert_contains "${hf_log_content}" "download mlx-community/Qwen4-35B-A3B-oQ4e-mtp --local-dir ${darwin_expected_dir}" "Darwin first run downloads oQ4e-mtp model";
assert_contains "${hf_log_content}" "download Qwen/Qwen4-35B-A3B tokenizer-compat/chat_template.jinja --local-dir ${darwin_expected_dir}" "Darwin first run downloads Qwen4 chat template";
assert_exists "${darwin_expected_tpl}" "Darwin first run creates tokenizer-compat/chat_template.jinja";
assert_exists "${darwin_expected_dir}/.download-complete" "Darwin first run writes .download-complete sentinel";
assert_contains "${vllm_log_content}" "serve ${darwin_expected_dir}" "Darwin first run invokes vllm serve with downloaded model dir";
assert_contains "${vllm_log_content}" "--chat-template ${darwin_expected_tpl}" "Darwin first run passes --chat-template to vllm serve";

# Darwin second run (both sentinel and chat template exist) skips hf completely
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u HOST -u PORT -u CTX_SIZE -u GPU_MEMORY_UTILIZATION -u MODEL -u VLLM_USE_RUST_FRONTEND -u VLLM_ENGINE_READY_TIMEOUT_S -u VLLM_TOOL_CALL_PARSER -u VLLM_REASONING_PARSER -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${darwin_models_life}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" medium --vllm 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "Darwin second run exits with code 0";
if [[ -z "${hf_log_content}" ]]; then
  echo "  [PASS] Darwin second run skips hf completely when sentinel and template exist";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Darwin second run unexpectedly invoked hf: '${hf_log_content}'";
  FAILED=$((FAILED + 1));
fi
assert_contains "${vllm_log_content}" "serve ${darwin_expected_dir}" "Darwin second run invokes vllm serve";

# Darwin --download-only runs both hf downloads, writes sentinel, does not invoke vllm
darwin_dl_only="${TEST_TMP_DIR}/darwin-models-dl-only";
darwin_dl_only_dir="${darwin_dl_only}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${darwin_dl_only}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" medium --vllm --download-only 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "Darwin --download-only exits with code 0";
assert_contains "${hf_log_content}" "download mlx-community/Qwen4-35B-A3B-oQ4e-mtp --local-dir ${darwin_dl_only_dir}" "Darwin --download-only downloads oQ4e-mtp model";
assert_contains "${hf_log_content}" "download Qwen/Qwen4-35B-A3B tokenizer-compat/chat_template.jinja --local-dir ${darwin_dl_only_dir}" "Darwin --download-only downloads chat template";
assert_exists "${darwin_dl_only_dir}/tokenizer-compat/chat_template.jinja" "Darwin --download-only creates chat template";
assert_exists "${darwin_dl_only_dir}/.download-complete" "Darwin --download-only writes sentinel";
if [[ -z "${vllm_log_content}" ]]; then
  echo "  [PASS] Darwin --download-only does not invoke vllm";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Darwin --download-only unexpectedly invoked vllm: '${vllm_log_content}'";
  FAILED=$((FAILED + 1));
fi

# Darwin --download-only --dry-run prints both hf download commands
set +e;
output=$(
  env -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${darwin_dl_only}" HF_BIN="${stub_hf}" VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --vllm --download-only --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Darwin --download-only --dry-run exits with code 0";
assert_contains "${output}" "${stub_hf} download mlx-community/Qwen4-35B-A3B-oQ4e-mtp --local-dir ${darwin_dl_only_dir}" "Darwin --download-only --dry-run prints model hf download command";
assert_contains "${output}" "${stub_hf} download Qwen/Qwen4-35B-A3B tokenizer-compat/chat_template.jinja --local-dir ${darwin_dl_only_dir}" "Darwin --download-only --dry-run prints template hf download command";

# 15g: Stale .download-complete without chat template on Darwin
echo "Test 15g: bin/run-model medium --vllm Darwin stale sentinel without chat template";
stale_models="${TEST_TMP_DIR}/darwin-stale-sentinel";
stale_dir="${stale_models}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
mkdir -p "${stale_dir}";
touch "${stale_dir}/.download-complete";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${stale_models}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" medium --vllm 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "Darwin stale sentinel run exits with code 0";
assert_contains "${hf_log_content}" "download Qwen/Qwen4-35B-A3B tokenizer-compat/chat_template.jinja --local-dir ${stale_dir}" "Darwin stale sentinel fetches missing chat template";
assert_not_contains "${hf_log_content}" "mlx-community/Qwen4-35B-A3B-oQ4e-mtp --local-dir" "Darwin stale sentinel does NOT re-download full model repo";
assert_exists "${stale_dir}/tokenizer-compat/chat_template.jinja" "Darwin stale sentinel creates chat template";
assert_contains "${vllm_log_content}" "serve ${stale_dir}" "Darwin stale sentinel launches vllm serve after template fetch";

stale_models_fail="${TEST_TMP_DIR}/darwin-stale-sentinel-fail";
stale_dir_fail="${stale_models_fail}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
mkdir -p "${stale_dir_fail}";
touch "${stale_dir_fail}/.download-complete";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${stale_models_fail}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" STUB_HF_FAIL=1 \
  "${RUN_MODEL}" medium --vllm 2>&1
);
status=$?;
set -e;
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 1 "${status}" "Darwin stale sentinel with failing hf exits with code 1";
if [[ -z "${vllm_log_content}" ]]; then
  echo "  [PASS] Darwin stale sentinel with failing hf does not invoke vllm";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Darwin stale sentinel with failing hf unexpectedly invoked vllm: '${vllm_log_content}'";
  FAILED=$((FAILED + 1));
fi

# 15h: First-run custom HF repo with chat_template.jinja auto-detected immediately on Darwin
echo "Test 15h: bin/run-model medium --vllm Darwin first-run custom HF repo chat_template.jinja auto-detection";
custom_hf_models="${TEST_TMP_DIR}/darwin-custom-hf";
custom_hf_dir="${custom_hf_models}/custom-org/custom-model";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${custom_hf_models}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  STUB_HF_WRITE_CHAT_TEMPLATE=1 \
  "${RUN_MODEL}" medium --vllm -m custom-org/custom-model 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "First-run custom HF repo exits with code 0";
assert_contains "${hf_log_content}" "download custom-org/custom-model --local-dir ${custom_hf_dir}" "First-run custom HF repo invokes hf download";
assert_exists "${custom_hf_dir}/chat_template.jinja" "First-run custom HF repo creates chat_template.jinja";
assert_exists "${custom_hf_dir}/.download-complete" "First-run custom HF repo writes .download-complete sentinel";
assert_contains "${vllm_log_content}" "--chat-template ${custom_hf_dir}/chat_template.jinja" "First-run custom HF repo passes auto-detected --chat-template to vllm";

: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${custom_hf_models}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  "${RUN_MODEL}" medium --vllm -m custom-org/custom-model 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 0 "${status}" "Second-run custom HF repo exits with code 0";
if [[ -z "${hf_log_content}" ]]; then
  echo "  [PASS] Second-run custom HF repo skips hf download";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Second-run custom HF repo unexpectedly invoked hf: '${hf_log_content}'";
  FAILED=$((FAILED + 1));
fi
assert_contains "${vllm_log_content}" "--chat-template ${custom_hf_dir}/chat_template.jinja" "Second-run custom HF repo matches first-run --chat-template";

# 15i: Darwin first-run partial two-step download failure (model succeeds, template fails)
echo "Test 15i: bin/run-model medium --vllm Darwin partial two-step download failure";
partial_fail_models="${TEST_TMP_DIR}/darwin-partial-fail";
partial_fail_dir="${partial_fail_models}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
: > "${hf_log}";
: > "${vllm_log}";
set +e;
output=$(
  env -u VLLM_CHAT_TEMPLATE \
  MODELS_DIR="${partial_fail_models}" HF_BIN="${stub_hf}" VLLM_BIN="${stub_vllm}" \
  VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 STUB_HF_LOG="${hf_log}" STUB_VLLM_LOG="${vllm_log}" \
  STUB_HF_FAIL_ON_FILE=1 \
  "${RUN_MODEL}" medium --vllm 2>&1
);
status=$?;
set -e;
hf_log_content="$(cat "${hf_log}")";
vllm_log_content="$(cat "${vllm_log}")";
assert_exit_code 1 "${status}" "Darwin partial two-step failure exits with code 1";
assert_contains "${hf_log_content}" "download mlx-community/Qwen4-35B-A3B-oQ4e-mtp --local-dir ${partial_fail_dir}" "Darwin partial failure ran model download first";
assert_contains "${hf_log_content}" "download Qwen/Qwen4-35B-A3B tokenizer-compat/chat_template.jinja --local-dir ${partial_fail_dir}" "Darwin partial failure attempted chat template download";
assert_exists "${partial_fail_dir}/config.json" "Darwin partial failure left downloaded model config.json";
assert_not_exists "${partial_fail_dir}/.download-complete" "Darwin partial failure does NOT write .download-complete sentinel";
assert_not_exists "${partial_fail_dir}/tokenizer-compat/chat_template.jinja" "Darwin partial failure did not create chat template";
if [[ -z "${vllm_log_content}" ]]; then
  echo "  [PASS] Darwin partial two-step failure does not invoke vllm";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Darwin partial two-step failure unexpectedly invoked vllm: '${vllm_log_content}'";
  FAILED=$((FAILED + 1));
fi

# 15j: Tilde expansion on VLLM_VENV_DIR
echo "Test 15j: bin/run-model medium --vllm expands leading ~ in VLLM_VENV_DIR";
tilde_venv_home="${TEST_TMP_DIR}/tilde-venv-home";
mkdir -p "${tilde_venv_home}/my-vllm-venv/bin";
cat > "${tilde_venv_home}/my-vllm-venv/bin/vllm" <<'EOF'
#!/usr/bin/env bash
exit 0;
EOF
chmod +x "${tilde_venv_home}/my-vllm-venv/bin/vllm";
set +e;
output=$(
  env -u VLLM_BIN \
  HOME="${tilde_venv_home}" VLLM_VENV_DIR="~/my-vllm-venv" \
  VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --vllm --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Tilde VLLM_VENV_DIR --dry-run exits with code 0";
assert_contains "${output}" "${tilde_venv_home}/my-vllm-venv/bin/vllm serve" "Expands ~ in VLLM_VENV_DIR when resolving vllm binary";

# Test 16: Error cases
echo "Test 16: bin/run-model --vllm error cases";

set +e;
output=$("${RUN_MODEL}" text --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects text --vllm with exit code 1";
assert_contains "${output}" "medium" "Error for text --vllm mentions medium";

set +e;
output=$("${RUN_MODEL}" transcription --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects transcription --vllm with exit code 1";
assert_contains "${output}" "medium" "Error for transcription --vllm mentions medium";

set +e;
output=$("${RUN_MODEL}" medium --vllm --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects medium --vllm --cli with exit code 1";
assert_contains "${output}" "--cli is not supported with --vllm" "Error explains --cli incompatibility with --vllm";

set +e;
output=$("${RUN_MODEL}" medium --download-only --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Accepts medium --download-only --dry-run without --vllm (exit 0)";

set +e;
output=$(VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm -m /tmp/opencode/some-dir --download-only 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --download-only on local path with exit code 1";
assert_contains "${output}" "--download-only" "Error for --download-only on local path mentions --download-only";

set +e;
output=$(VLLM_BIN="${stub_vllm}" VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm -m "${TEST_TMP_DIR}/does-not-exist-dir" 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects nonexistent local model directory with exit code 1";
assert_contains "${output}" "not found" "Error for missing local model directory mentions not found";

models_no_hf="${TEST_TMP_DIR}/models-no-hf";
set +e;
output=$(MODELS_DIR="${models_no_hf}" HF_BIN="/nonexistent/hf" VLLM_BIN="${stub_vllm}" VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Missing hf binary exits with code 1";
assert_contains "${output}" "bin/configure-python" "Missing hf binary error directs to bin/configure-python";

models_no_vllm="${TEST_TMP_DIR}/models-no-vllm";
mkdir -p "${models_no_vllm}/Qwen/Qwen4-35B-A3B-FP8";
touch "${models_no_vllm}/Qwen/Qwen4-35B-A3B-FP8/.download-complete";
set +e;
output=$(MODELS_DIR="${models_no_vllm}" VLLM_BIN="/nonexistent/vllm" VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Missing vllm binary exits with code 1";
assert_contains "${output}" "EXTENDED_BOOTSTRAP=true bin/configure-vllm" "Missing vllm binary error directs to EXTENDED_BOOTSTRAP=true bin/configure-vllm";

# Test 16b: Darwin non-arm64 rejection
echo "Test 16b: bin/run-model medium --vllm rejects Darwin x86_64";
set +e;
output=$(VLLM_UNAME_S=Darwin VLLM_UNAME_M=x86_64 "${RUN_MODEL}" medium --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects Darwin x86_64 with exit code 1";
assert_contains "${output}" "Apple Silicon" "Darwin x86_64 error mentions Apple Silicon";
assert_contains "${output}" "x86_64" "Darwin x86_64 error reports detected x86_64 arch";

# Test 16c: Removed multi --vllm rejection
echo "Test 16c: bin/run-model multi --vllm is rejected";
set +e;
output=$(VLLM_UNAME_S=Linux "${RUN_MODEL}" multi --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects removed purpose multi with --vllm";

# Test 17: JZALESKI_AI_TOOLS_API_KEY and non-loopback enforcement under --vllm
echo "Test 17: bin/run-model medium --vllm API-key propagation and non-loopback enforcement";
set +e;
output=$(JZALESKI_AI_TOOLS_API_KEY="0123456789abcdef0123456789abcdef" VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "vLLM --dry-run with JZALESKI_AI_TOOLS_API_KEY exits with code 0";
assert_contains "${output}" "--api-key [REDACTED]" "vLLM --dry-run redacts API key";
assert_not_contains "${output}" "0123456789abcdef0123456789abcdef" "vLLM --dry-run does not leak raw API key";

set +e;
output=$(HOST=0.0.0.0 JZALESKI_AI_TOOLS_API_KEY="" VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "vLLM rejects unset key on HOST=0.0.0.0 with exit code 1";
assert_contains "${output}" "JZALESKI_AI_TOOLS_API_KEY" "vLLM non-loopback error mentions JZALESKI_AI_TOOLS_API_KEY";

set +e;
output=$(HOST="0.0.0.0,::" JZALESKI_AI_TOOLS_API_KEY="" VLLM_UNAME_S=Linux "${RUN_MODEL}" medium --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "vLLM rejects unset key on HOST=0.0.0.0,:: with exit code 1";
assert_contains "${output}" "JZALESKI_AI_TOOLS_API_KEY" "vLLM dual-stack non-loopback error mentions JZALESKI_AI_TOOLS_API_KEY";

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
