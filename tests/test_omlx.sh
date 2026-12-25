#!/usr/bin/env bash

set -e;

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)";
CONFIGURE_OMLX="${REPO_ROOT}/bin/configure-omlx";
INSTALL_DEPS="${REPO_ROOT}/bin/install-dependencies";
BOOTSTRAP="${REPO_ROOT}/bin/bootstrap";
REAL_PYTHON3="$(command -v python3 2>/dev/null || true)";

TEST_TMP_DIR="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/test-omlx.XXXXXX")" && pwd -P)";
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

echo "=== Running oMLX Test Harness ===";

# =============================================================================
# Section 1: bin/install-dependencies, bin/bootstrap, and bin/configure-omlx
# =============================================================================

# Test 1: bin/install-dependencies does not contain llama.cpp
echo "Test 1: bin/install-dependencies removes Homebrew llama.cpp";
install_deps_content="$(cat "${INSTALL_DEPS}")";
assert_not_contains "${install_deps_content}" "llama.cpp" "bin/install-dependencies does not contain llama.cpp";

# Test 2: bin/bootstrap lists configure-omlx after configure-vllm
echo "Test 2: bin/bootstrap lists configure-omlx after configure-vllm";
bootstrap_content="$(cat "${BOOTSTRAP}")";
assert_contains "${bootstrap_content}" "configure-omlx" "bin/bootstrap contains configure-omlx";
vllm_line="$(grep -n "configure-vllm" "${BOOTSTRAP}" | head -n 1 | cut -d: -f1)";
vllm_line="${vllm_line:-0}";
omlx_line="$(grep -n "configure-omlx" "${BOOTSTRAP}" | head -n 1 | cut -d: -f1)";
omlx_line="${omlx_line:-0}";
if [[ "${vllm_line}" -gt 0 && "${omlx_line}" -gt "${vllm_line}" ]]; then
  echo "  [PASS] configure-omlx appears after configure-vllm in bin/bootstrap";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected configure-omlx (line ${omlx_line}) after configure-vllm (line ${vllm_line})";
  FAILED=$((FAILED + 1));
fi

# Test 3: bin/configure-omlx --help and unknown flag
echo "Test 3: bin/configure-omlx --help and unknown flag";
set +e;
output=$("${CONFIGURE_OMLX}" --help 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 on --help";
assert_contains "${output}" "EXTENDED_BOOTSTRAP" "Help mentions EXTENDED_BOOTSTRAP";
assert_contains "${output}" "OMLX_VENV_DIR" "Help mentions OMLX_VENV_DIR";
assert_contains "${output}" "OMLX_DIR" "Help mentions OMLX_DIR";

set +e;
output=$("${CONFIGURE_OMLX}" --bad-flag 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects unknown flag with exit code 1";
assert_contains "${output}" "Unknown" "Prints unknown option error";

# Test 4: Zero-side-effect skip gates
echo "Test 4: bin/configure-omlx zero-side-effect skip gates";

# 4a: Linux
linux_home="${TEST_TMP_DIR}/linux-home";
mkdir -p "${linux_home}";
set +e;
output=$(HOME="${linux_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Linux OMLX_UNAME_M=x86_64 "${CONFIGURE_OMLX}" 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 on Linux";
assert_contains "${output}" "macOS" "Linux skip message mentions macOS";
assert_not_exists "${linux_home}/.bashrc" "Does not create .bashrc on Linux";
assert_not_exists "${linux_home}/.zshrc" "Does not create .zshrc on Linux";
assert_not_exists "${linux_home}/.local/share/omlx" "Does not create .local/share/omlx on Linux";
assert_not_exists "${linux_home}/.local/bin" "Does not create .local/bin on Linux";
assert_not_exists "${linux_home}/src/jundot" "Does not create src/jundot on Linux";

# 4b: Darwin x86_64
intel_home="${TEST_TMP_DIR}/intel-home";
mkdir -p "${intel_home}";
set +e;
output=$(HOME="${intel_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=x86_64 "${CONFIGURE_OMLX}" 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 on Darwin x86_64";
assert_contains "${output}" "Apple Silicon" "Intel macOS skip message mentions Apple Silicon";
assert_not_exists "${intel_home}/.bashrc" "Does not create .bashrc on Darwin x86_64";
assert_not_exists "${intel_home}/.zshrc" "Does not create .zshrc on Darwin x86_64";
assert_not_exists "${intel_home}/.local/share/omlx" "Does not create .local/share/omlx on Darwin x86_64";
assert_not_exists "${intel_home}/.local/bin" "Does not create .local/bin on Darwin x86_64";
assert_not_exists "${intel_home}/src/jundot" "Does not create src/jundot on Darwin x86_64";

# 4c: Unset EXTENDED_BOOTSTRAP on Darwin arm64
no_ext_home="${TEST_TMP_DIR}/no-ext-home";
mkdir -p "${no_ext_home}";
set +e;
output=$(HOME="${no_ext_home}" EXTENDED_BOOTSTRAP="" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 "${CONFIGURE_OMLX}" 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 on Darwin arm64 when EXTENDED_BOOTSTRAP is unset";
assert_contains "${output}" "EXTENDED_BOOTSTRAP is not set" "Skip notice mentions EXTENDED_BOOTSTRAP is not set";
assert_not_exists "${no_ext_home}/.bashrc" "Does not create .bashrc when EXTENDED_BOOTSTRAP unset";
assert_not_exists "${no_ext_home}/.zshrc" "Does not create .zshrc when EXTENDED_BOOTSTRAP unset";
assert_not_exists "${no_ext_home}/.local/share/omlx" "Does not create .local/share/omlx when EXTENDED_BOOTSTRAP unset";
assert_not_exists "${no_ext_home}/.local/bin" "Does not create .local/bin when EXTENDED_BOOTSTRAP unset";
assert_not_exists "${no_ext_home}/src/jundot" "Does not create src/jundot when EXTENDED_BOOTSTRAP unset";

# Test 5: --dry-run and Python validation on Darwin arm64
echo "Test 5: bin/configure-omlx --dry-run and Python version/arch validation";
dry_home="${TEST_TMP_DIR}/dry-home";
mkdir -p "${dry_home}";

fake_py312="${TEST_TMP_DIR}/fake-python-3.12-arm64";
cat > "${fake_py312}" <<'EOF'
#!/usr/bin/env bash
echo "3 12 arm64"
EOF
chmod +x "${fake_py312}";

set +e;
output=$(
  env -u OMLX_VENV_DIR -u OMLX_DIR -u OMLX_REPO_URL -u OMLX_BRANCH -u OMLX_SKIP_KERNELS \
  HOME="${dry_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 OMLX_PYTHON="${fake_py312}" \
  "${CONFIGURE_OMLX}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Darwin arm64 --dry-run exits with code 0";
assert_contains "${output}" "${dry_home}/.local/share/omlx/venv" "Prints planned OMLX_VENV_DIR";
assert_contains "${output}" "${dry_home}/src/jundot/omlx" "Prints planned OMLX_DIR";
assert_contains "${output}" "https://github.com/jundot/omlx.git" "Prints planned OMLX_REPO_URL";
assert_contains "${output}" "${dry_home}/.local/bin/omlx -> ${dry_home}/.local/share/omlx/venv/bin/omlx" "Prints planned symlink";
assert_not_exists "${dry_home}/.bashrc" "--dry-run does not create .bashrc";
assert_not_exists "${dry_home}/.zshrc" "--dry-run does not create .zshrc";
assert_not_exists "${dry_home}/.local/share/omlx" "--dry-run does not create .local/share/omlx";
assert_not_exists "${dry_home}/.local/bin" "--dry-run does not create .local/bin";
assert_not_exists "${dry_home}/src/jundot" "--dry-run does not create src/jundot";

# Path normalization (~ and relative)
set +e;
output=$(
  cd "${TEST_TMP_DIR}" && \
  HOME="${dry_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 OMLX_PYTHON="${fake_py312}" \
  OMLX_VENV_DIR="~/custom-omlx-venv" OMLX_DIR="rel-omlx-dir" \
  "${CONFIGURE_OMLX}" --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--dry-run with tilde/relative paths exits with code 0";
assert_contains "${output}" "${dry_home}/custom-omlx-venv" "Expands tilde in OMLX_VENV_DIR";
assert_contains "${output}" "${TEST_TMP_DIR}/rel-omlx-dir" "Resolves relative OMLX_DIR";

# Python version bounds (>= 3.11, < 3.14, native arm64)
fake_py310="${TEST_TMP_DIR}/fake-python-3.10-arm64";
cat > "${fake_py310}" <<'EOF'
#!/usr/bin/env bash
echo "3 10 arm64"
EOF
chmod +x "${fake_py310}";

fake_py311="${TEST_TMP_DIR}/fake-python-3.11-arm64";
cat > "${fake_py311}" <<'EOF'
#!/usr/bin/env bash
echo "3 11 arm64"
EOF
chmod +x "${fake_py311}";

fake_py314="${TEST_TMP_DIR}/fake-python-3.14-arm64";
cat > "${fake_py314}" <<'EOF'
#!/usr/bin/env bash
echo "3 14 arm64"
EOF
chmod +x "${fake_py314}";

fake_py312_x86="${TEST_TMP_DIR}/fake-python-3.12-x86_64";
cat > "${fake_py312_x86}" <<'EOF'
#!/usr/bin/env bash
echo "3 12 x86_64"
EOF
chmod +x "${fake_py312_x86}";

set +e;
output=$(HOME="${dry_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 OMLX_PYTHON="${fake_py310}" "${CONFIGURE_OMLX}" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects Python 3.10 with exit code 1";
assert_contains "${output}" "bin/configure-python" "Python 3.10 error directs to bin/configure-python";

set +e;
output=$(HOME="${dry_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 OMLX_PYTHON="${fake_py311}" "${CONFIGURE_OMLX}" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Accepts Python 3.11 on Darwin arm64";

set +e;
output=$(HOME="${dry_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 OMLX_PYTHON="${fake_py314}" "${CONFIGURE_OMLX}" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects Python 3.14 with exit code 1";

set +e;
output=$(HOME="${dry_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 OMLX_PYTHON="${fake_py312_x86}" "${CONFIGURE_OMLX}" --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects x86_64 Python on Darwin arm64";
assert_contains "${output}" "arm64" "Non-arm64 Python error mentions arm64";

# Test 6: Stubbed full Darwin arm64 build (with custom Metal kernels + venv mismatch recreation)
echo "Test 6: bin/configure-omlx stubbed Darwin arm64 full build with custom Metal kernels";
fake_omlx_origin="${TEST_TMP_DIR}/fake-omlx-origin";
mkdir -p "${fake_omlx_origin}/omlx";
cat > "${fake_omlx_origin}/pyproject.toml" <<'EOF'
[build-system]
requires = ["setuptools>=68.0", "cmake>=3.24", "nanobind>=2.0.0", "mlx>=0.22.0", "wheel"]
build-backend = "setuptools.build_meta"

[project]
name = "omlx"
version = "0.1.0"
requires-python = ">=3.11,<3.14"
EOF
cat > "${fake_omlx_origin}/setup.py" <<'EOF'
# stub setup.py
EOF
git -C "${fake_omlx_origin}" init -b main >/dev/null 2>&1;
git -C "${fake_omlx_origin}" config user.email "test@example.com";
git -C "${fake_omlx_origin}" config user.name "Test User";
git -C "${fake_omlx_origin}" add . >/dev/null 2>&1;
git -C "${fake_omlx_origin}" commit -m "init" >/dev/null 2>&1;

stub_xcrun_ok="${TEST_TMP_DIR}/stub-xcrun-ok";
mkdir -p "${stub_xcrun_ok}";
cat > "${stub_xcrun_ok}/xcrun" <<'EOF'
#!/usr/bin/env bash
set -e;
# Expect: -sdk macosx metal -o <out> <src>
out_file="";
args=("$@");
for ((i=0; i<${#args[@]}; i++)); do
  if [[ "${args[$i]}" == "-o" ]]; then
    out_file="${args[$((i+1))]}";
  fi
done
if [[ -n "${out_file}" ]]; then
  echo "stub-metallib" > "${out_file}";
fi
exit 0;
EOF
chmod +x "${stub_xcrun_ok}/xcrun";

stub_xcrun_missing="${TEST_TMP_DIR}/stub-xcrun-missing";
mkdir -p "${stub_xcrun_missing}";
cat > "${stub_xcrun_missing}/xcrun" <<'EOF'
#!/usr/bin/env bash
echo "xcrun: error: unable to find utility \"metal\", not a developer tool or in PATH" >&2;
exit 72;
EOF
chmod +x "${stub_xcrun_missing}/xcrun";

fake_py312_builder="${TEST_TMP_DIR}/fake-python-3.12-builder";
cat > "${fake_py312_builder}" <<EOF
#!/usr/bin/env bash
set -e;
if [[ "\${1:-}" == "-c" ]]; then
  echo "3 12 arm64";
  exit 0;
fi
if [[ "\${1:-}" == "-m" && "\${2:-}" == "venv" && -n "\${3:-}" ]]; then
  venv_dir="\${3}";
  mkdir -p "\${venv_dir}/bin";
  echo "home = /usr/bin" > "\${venv_dir}/pyvenv.cfg";
  cat > "\${venv_dir}/bin/python" <<'PYEOF'
#!/usr/bin/env bash
set -e;
if [[ "\${1:-}" == "-c" ]]; then
  code="\${2:-}";
  if [[ "\${code}" == *"sys.version_info"* ]]; then
    echo "3 12";
    exit 0;
  fi
  if [[ "\${code}" == *"tomllib"* ]]; then
    exec "${REAL_PYTHON3}" -c "\${code}" "\${@:3}";
  fi
  if [[ "\${code}" == *"native_kernel_status"* ]]; then
    echo "NATIVE_KERNEL_CHECK: \${code}" >> "\${STUB_PY_LOG}";
    echo "{'available': True}";
    exit 0;
  fi
fi
if [[ "\${1:-}" == "setup.py" ]]; then
  echo "SETUP_PY pwd=\$(pwd) OMLX_WITH_CUSTOM_KERNEL=\${OMLX_WITH_CUSTOM_KERNEL:-} args=\$*" >> "\${STUB_PY_LOG}";
  exit 0;
fi
echo "Unexpected venv python args: \$*" >&2;
exit 1;
PYEOF
  chmod +x "\${venv_dir}/bin/python";
  cat > "\${venv_dir}/bin/pip" <<'PIPEOF'
#!/usr/bin/env bash
echo "\$*" >> "\${STUB_PIP_LOG}";
PIPEOF
  chmod +x "\${venv_dir}/bin/pip";
  cat > "\${venv_dir}/bin/omlx" <<'OMLXEOF'
#!/usr/bin/env bash
echo "omlx 0.1.0-stub";
OMLXEOF
  chmod +x "\${venv_dir}/bin/omlx";
  exit 0;
fi
echo "Unexpected fake_py312_builder args: \$*" >&2;
exit 1;
EOF
chmod +x "${fake_py312_builder}";

e2e_home="${TEST_TMP_DIR}/e2e-home";
mkdir -p "${e2e_home}/.local/share/omlx/venv/bin";
echo "home = /usr/bin" > "${e2e_home}/.local/share/omlx/venv/pyvenv.cfg";
cat > "${e2e_home}/.local/share/omlx/venv/bin/python" <<'EOF'
#!/usr/bin/env bash
echo "3 14";
EOF
chmod +x "${e2e_home}/.local/share/omlx/venv/bin/python";
touch "${e2e_home}/.local/share/omlx/venv/STALE_314_MARKER";

pip_log="${TEST_TMP_DIR}/e2e-pip.log";
py_log="${TEST_TMP_DIR}/e2e-py.log";
: > "${pip_log}";
: > "${py_log}";

set +e;
output=$(
  env -u OMLX_VENV_DIR -u OMLX_DIR -u OMLX_BRANCH -u OMLX_SKIP_KERNELS \
  PATH="${stub_xcrun_ok}:${PATH}" \
  HOME="${e2e_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  OMLX_PYTHON="${fake_py312_builder}" OMLX_REPO_URL="file://${fake_omlx_origin}" \
  STUB_PIP_LOG="${pip_log}" STUB_PY_LOG="${py_log}" \
  "${CONFIGURE_OMLX}" 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Stubbed full build with Metal exits with code 0";
assert_contains "${output}" "3.14" "Reports mismatched existing venv Python 3.14";
assert_contains "${output}" "3.12" "Reports target Python 3.12";
assert_contains "${output}" "recreating" "Reports recreating mismatched venv";
assert_not_exists "${e2e_home}/.local/share/omlx/venv/STALE_314_MARKER" "Removes stale 3.14 venv marker on recreation";
assert_exists "${e2e_home}/src/jundot/omlx/.git" "Clones omlx repo into default OMLX_DIR";
assert_exists "${e2e_home}/.bashrc" "Configures .bashrc";
assert_exists "${e2e_home}/.zshrc" "Configures .zshrc";

pip_log_content="$(cat "${pip_log}")";
py_log_content="$(cat "${py_log}")";
assert_contains "${pip_log_content}" "install --upgrade pip" "Upgrades pip in venv";
assert_contains "${pip_log_content}" "install --upgrade -e ${e2e_home}/src/jundot/omlx" "Installs editable omlx";
assert_contains "${pip_log_content}" "install --quiet setuptools>=68.0 cmake>=3.24 nanobind>=2.0.0 mlx>=0.22.0" "Installs kernel build deps from pyproject.toml";
assert_not_contains "${pip_log_content}" "wheel" "Filters kernel deps to setuptools/cmake/nanobind/mlx";
assert_contains "${py_log_content}" "SETUP_PY pwd=${e2e_home}/src/jundot/omlx OMLX_WITH_CUSTOM_KERNEL=1 args=setup.py build_ext --inplace --force" "Builds custom Metal kernels with OMLX_WITH_CUSTOM_KERNEL=1";
assert_contains "${py_log_content}" "from omlx.custom_kernels import native_kernel_status" "Verifies native_kernel_status";

assert_exists "${e2e_home}/.local/bin/omlx" "Creates ~/.local/bin/omlx symlink";
symlink_target="$(readlink "${e2e_home}/.local/bin/omlx" 2>/dev/null || echo "")";
if [[ "${symlink_target}" == "${e2e_home}/.local/share/omlx/venv/bin/omlx" ]]; then
  echo "  [PASS] ~/.local/bin/omlx points to venv/bin/omlx";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected ~/.local/bin/omlx -> '${e2e_home}/.local/share/omlx/venv/bin/omlx', got '${symlink_target}'";
  FAILED=$((FAILED + 1));
fi
assert_contains "${output}" "omlx 0.1.0-stub" "Prints omlx --version output";

# Test 6b: Re-run with matching 3.12 venv reuses it
: > "${pip_log}";
: > "${py_log}";
set +e;
output=$(
  env -u OMLX_VENV_DIR -u OMLX_DIR -u OMLX_BRANCH -u OMLX_SKIP_KERNELS \
  PATH="${stub_xcrun_ok}:${PATH}" \
  HOME="${e2e_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  OMLX_PYTHON="${fake_py312_builder}" OMLX_REPO_URL="file://${fake_omlx_origin}" \
  STUB_PIP_LOG="${pip_log}" STUB_PY_LOG="${py_log}" \
  "${CONFIGURE_OMLX}" 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Re-run with matching 3.12 venv exits with code 0";
assert_contains "${output}" "Using existing oMLX virtual environment" "Reuses matching 3.12 venv";

# Test 7: Missing Metal compiler fallback (non-fatal warning, skips custom kernels)
echo "Test 7: bin/configure-omlx missing Metal compiler fallback";
no_metal_home="${TEST_TMP_DIR}/no-metal-home";
mkdir -p "${no_metal_home}";
no_metal_pip_log="${TEST_TMP_DIR}/no-metal-pip.log";
no_metal_py_log="${TEST_TMP_DIR}/no-metal-py.log";
: > "${no_metal_pip_log}";
: > "${no_metal_py_log}";

set +e;
output=$(
  env -u OMLX_VENV_DIR -u OMLX_DIR -u OMLX_BRANCH -u OMLX_SKIP_KERNELS \
  PATH="${stub_xcrun_missing}:${PATH}" \
  HOME="${no_metal_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  OMLX_PYTHON="${fake_py312_builder}" OMLX_REPO_URL="file://${fake_omlx_origin}" \
  STUB_PIP_LOG="${no_metal_pip_log}" STUB_PY_LOG="${no_metal_py_log}" \
  "${CONFIGURE_OMLX}" 2>&1
);
status=$?;
set -e;
no_metal_py_content="$(cat "${no_metal_py_log}")";
assert_exit_code 0 "${status}" "Missing Metal compiler falls back without failing (exit 0)";
assert_contains "${output}" "Metal" "Warns about missing Metal compiler";
assert_not_contains "${no_metal_py_content}" "SETUP_PY" "Does not run setup.py build_ext when Metal compiler is missing";
assert_exists "${no_metal_home}/.local/bin/omlx" "Still installs ~/.local/bin/omlx symlink when Metal compiler is missing";

# Test 8: OMLX_SKIP_KERNELS=true skips custom kernel build even when Metal is available
echo "Test 8: bin/configure-omlx OMLX_SKIP_KERNELS=true";
skip_k_home="${TEST_TMP_DIR}/skip-k-home";
mkdir -p "${skip_k_home}";
skip_k_pip_log="${TEST_TMP_DIR}/skip-k-pip.log";
skip_k_py_log="${TEST_TMP_DIR}/skip-k-py.log";
: > "${skip_k_pip_log}";
: > "${skip_k_py_log}";

set +e;
output=$(
  env -u OMLX_VENV_DIR -u OMLX_DIR -u OMLX_BRANCH \
  PATH="${stub_xcrun_ok}:${PATH}" \
  HOME="${skip_k_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  OMLX_PYTHON="${fake_py312_builder}" OMLX_REPO_URL="file://${fake_omlx_origin}" \
  OMLX_SKIP_KERNELS=true STUB_PIP_LOG="${skip_k_pip_log}" STUB_PY_LOG="${skip_k_py_log}" \
  "${CONFIGURE_OMLX}" 2>&1
);
status=$?;
set -e;
skip_k_py_content="$(cat "${skip_k_py_log}")";
assert_exit_code 0 "${status}" "OMLX_SKIP_KERNELS=true exits with code 0";
assert_contains "${output}" "OMLX_SKIP_KERNELS=true" "Reports skipping custom kernels";
assert_not_contains "${skip_k_py_content}" "SETUP_PY" "Does not run setup.py build_ext when OMLX_SKIP_KERNELS=true";
assert_exists "${skip_k_home}/.local/bin/omlx" "Installs ~/.local/bin/omlx symlink when OMLX_SKIP_KERNELS=true";

# Test 9: Unsafe OMLX_VENV_DIR guards
echo "Test 9: bin/configure-omlx refuses unsafe OMLX_VENV_DIR";
guard_home="${TEST_TMP_DIR}/guard-home";
non_venv_dir="${TEST_TMP_DIR}/non-venv-dir";
mkdir -p "${guard_home}" "${non_venv_dir}";
touch "${non_venv_dir}/KEEP_ME.txt";

set +e;
output=$(
  PATH="${stub_xcrun_ok}:${PATH}" \
  HOME="${guard_home}" EXTENDED_BOOTSTRAP=true OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  OMLX_PYTHON="${fake_py312_builder}" OMLX_REPO_URL="file://${fake_omlx_origin}" \
  OMLX_VENV_DIR="${non_venv_dir}" OMLX_SKIP_KERNELS=true \
  "${CONFIGURE_OMLX}" 2>&1
);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Refuses non-venv OMLX_VENV_DIR with exit code 1";
assert_exists "${non_venv_dir}/KEEP_ME.txt" "Preserves existing files in non-venv directory";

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
