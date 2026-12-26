#!/usr/bin/env bash

set -e;

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)";
CONFIGURE_OMLX="${REPO_ROOT}/bin/configure-omlx";
RUN_MODEL="${REPO_ROOT}/bin/run-model";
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

# Test 2: bin/bootstrap lists engines alphabetically (llama.cpp, omlx, vllm)
echo "Test 2: bin/bootstrap lists engines alphabetically (configure-llama-dot-cpp, configure-omlx, configure-vllm)";
bootstrap_content="$(cat "${BOOTSTRAP}")";
assert_contains "${bootstrap_content}" "configure-omlx" "bin/bootstrap contains configure-omlx";
llama_line="$(grep -n "configure-llama-dot-cpp" "${BOOTSTRAP}" | head -n 1 | cut -d: -f1)";
llama_line="${llama_line:-0}";
omlx_line="$(grep -n "configure-omlx" "${BOOTSTRAP}" | head -n 1 | cut -d: -f1)";
omlx_line="${omlx_line:-0}";
vllm_line="$(grep -n "configure-vllm" "${BOOTSTRAP}" | head -n 1 | cut -d: -f1)";
vllm_line="${vllm_line:-0}";
if [[ "${llama_line}" -gt 0 && "${omlx_line}" -gt "${llama_line}" && "${vllm_line}" -gt "${omlx_line}" ]]; then
  echo "  [PASS] Engines are ordered alphabetically in bin/bootstrap (configure-llama-dot-cpp < configure-omlx < configure-vllm)";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected configure-llama-dot-cpp (${llama_line}) < configure-omlx (${omlx_line}) < configure-vllm (${vllm_line})";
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
# Section 2: bin/run-model medium --omlx
# =============================================================================

echo "Test 10: bin/run-model --omlx flag conflicts and platform/tier validation";

# 10a: --omlx --vllm conflict
set +e;
output=$(OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 "${RUN_MODEL}" medium --omlx --vllm --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --omlx --vllm with exit code 1";
assert_contains "${output}" "--vllm" "Reports --vllm conflict";

# 10b: --omlx --cli conflict
set +e;
output=$(OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 "${RUN_MODEL}" medium --omlx --cli --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --omlx --cli with exit code 1";
assert_contains "${output}" "--cli" "Reports --cli conflict";

# 10c: Unsupported tier (text --omlx)
set +e;
output=$(OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 "${RUN_MODEL}" text --omlx --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects text --omlx with exit code 1";
assert_contains "${output}" "medium" "Reports --omlx is only supported for medium";

# 10d: Linux rejection
set +e;
output=$(OMLX_UNAME_S=Linux OMLX_UNAME_M=x86_64 "${RUN_MODEL}" medium --omlx --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --omlx on Linux with exit code 1";
assert_contains "${output}" "macOS" "Linux error mentions macOS";

# 10e: Intel macOS rejection
set +e;
output=$(OMLX_UNAME_S=Darwin OMLX_UNAME_M=x86_64 "${RUN_MODEL}" medium --omlx --dry-run 2>&1);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects --omlx on Darwin x86_64 with exit code 1";
assert_contains "${output}" "arm64" "Intel macOS error mentions arm64";

# Test 11: --dry-run output, keyless loopback & non-loopback handling, --no-cache, and HOST="0.0.0.0,::"
echo "Test 11: bin/run-model medium --omlx --dry-run and keyless bind rules";
run_home="${TEST_TMP_DIR}/run-home";
mkdir -p "${run_home}";

set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "medium --omlx --dry-run exits with code 0";
assert_contains "${output}" "omlx serve" "Dry-run emits omlx serve";
assert_contains "${output}" "--base-path ${run_home}/.omlx" "Dry-run emits default --base-path";
assert_contains "${output}" "--model-dir ${run_home}/.omlx/run-model-dir" "Dry-run emits default --model-dir";
assert_contains "${output}" "--host 127.0.0.1" "Dry-run emits --host 127.0.0.1";
assert_contains "${output}" "--port 8080" "Dry-run emits --port 8080";
assert_contains "${output}" "--paged-ssd-cache-dir ${run_home}/.omlx/cache" "Dry-run emits --paged-ssd-cache-dir";
assert_contains "${output}" "--hot-cache-max-size 8GB" "Dry-run emits --hot-cache-max-size 8GB";
assert_contains "${output}" "--headless" "Dry-run disables admin web UI (--headless) by default";
assert_not_contains "${output}" "--api-key" "Loopback dry-run omits --api-key";
assert_not_exists "${run_home}/.omlx" "Dry-run does not create ~/.omlx";

# 11a-ter: --admin and OMLX_ADMIN=true omit --headless, --no-admin restores --headless
set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx --admin --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "medium --omlx --admin --dry-run exits with code 0";
assert_not_contains "${output}" "--headless" "--admin omits --headless to enable /admin UI";

set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  OMLX_ADMIN=true \
  "${RUN_MODEL}" medium --omlx --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "OMLX_ADMIN=true medium --omlx --dry-run exits with code 0";
assert_not_contains "${output}" "--headless" "OMLX_ADMIN=true omits --headless";

set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  OMLX_ADMIN=true \
  "${RUN_MODEL}" medium --omlx --no-admin --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "OMLX_ADMIN=true --no-admin --dry-run exits with code 0";
assert_contains "${output}" "--headless" "--no-admin overrides OMLX_ADMIN=true and emits --headless";

# 11a-bis: Loopback variants (localhost, [::1]) also omit --api-key
set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="localhost, [::1]" \
  "${RUN_MODEL}" medium --omlx --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Loopback HOST='localhost, [::1]' --dry-run exits with code 0";
assert_not_contains "${output}" "--api-key" "Loopback list 'localhost, [::1]' omits --api-key";

# 11b: --no-cache
set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx --no-cache --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "medium --omlx --no-cache --dry-run exits with code 0";
assert_contains "${output}" "--no-cache" "--no-cache emits --no-cache";
assert_not_contains "${output}" "--paged-ssd-cache-dir" "--no-cache omits --paged-ssd-cache-dir";
assert_not_contains "${output}" "--hot-cache-max-size" "--no-cache omits --hot-cache-max-size";
assert_not_contains "${output}" "--api-key" "Loopback --no-cache omits --api-key";

# 11c: Non-loopback dry-run emits --api-key [EPHEMERAL] without creating settings.json
set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="0.0.0.0" \
  "${RUN_MODEL}" medium --omlx --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "HOST=0.0.0.0 --dry-run exits with code 0";
assert_contains "${output}" "--host 0.0.0.0" "Dry-run emits --host 0.0.0.0";
assert_contains "${output}" "--api-key [EPHEMERAL]" "HOST=0.0.0.0 dry-run emits --api-key [EPHEMERAL]";
assert_not_exists "${run_home}/.omlx/settings.json" "HOST=0.0.0.0 dry-run does not create settings.json";

set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="0.0.0.0,::" \
  "${RUN_MODEL}" medium --omlx --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "HOST=0.0.0.0,:: --dry-run exits with code 0";
assert_contains "${output}" "--host 0.0.0.0,::" "Preserves dual-stack --host 0.0.0.0,:: for omlx";
assert_contains "${output}" "--api-key [EPHEMERAL]" "HOST=0.0.0.0,:: dry-run emits --api-key [EPHEMERAL]";
assert_not_exists "${run_home}/.omlx/settings.json" "HOST=0.0.0.0,:: dry-run does not create settings.json";

# 11d: extra_args --host / -H override detection on dry-run
set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx --dry-run -- --host 0.0.0.0 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "extra_args --host 0.0.0.0 --dry-run exits with code 0";
assert_contains "${output}" "--api-key [EPHEMERAL]" "extra_args --host 0.0.0.0 triggers --api-key [EPHEMERAL]";
assert_not_exists "${run_home}/.omlx/settings.json" "extra_args --host 0.0.0.0 dry-run does not create settings.json";

set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="0.0.0.0" \
  "${RUN_MODEL}" medium --omlx --dry-run -- --host 127.0.0.1 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "extra_args last-flag loopback override exits with code 0";
assert_not_contains "${output}" "--api-key" "Last host flag --host 127.0.0.1 wins over HOST=0.0.0.0";

# 11e: OMLX_API_KEY and extra_args --api-key suppress [EPHEMERAL]
set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="0.0.0.0" OMLX_API_KEY="user-supplied-env-key" \
  "${RUN_MODEL}" medium --omlx --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "HOST=0.0.0.0 with OMLX_API_KEY --dry-run exits with code 0";
assert_not_contains "${output}" "[EPHEMERAL]" "OMLX_API_KEY suppresses --api-key [EPHEMERAL]";

set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="0.0.0.0" \
  "${RUN_MODEL}" medium --omlx --dry-run -- --api-key user-cli-key 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "HOST=0.0.0.0 with extra_args --api-key --dry-run exits with code 0";
assert_not_contains "${output}" "[EPHEMERAL]" "extra_args --api-key suppresses [EPHEMERAL]";

# Test 12: Missing omlx binary remediation on live run
echo "Test 12: bin/run-model medium --omlx missing binary remediation";
missing_bin_home="${TEST_TMP_DIR}/missing-bin-home";
mkdir -p "${missing_bin_home}";
set +e;
output=$(
  HOME="${missing_bin_home}" PATH="/usr/bin:/bin" OMLX_VENV_DIR="${missing_bin_home}/.local/share/omlx/venv" \
  OMLX_BIN="/nonexistent/omlx-missing-bin" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx 2>&1
);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Missing omlx binary exits with code 1";
assert_contains "${output}" "EXTENDED_BOOTSTRAP=true bin/configure-omlx" "Missing omlx error prints configure-omlx command";

# Test 13: --download-only --dry-run and local path rejection
echo "Test 13: bin/run-model medium --omlx --download-only";
dl_models_dir="${TEST_TMP_DIR}/dl-models";
set +e;
output=$(
  HOME="${run_home}" MODELS_DIR="${dl_models_dir}" HF_BIN="hf" \
  OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx --download-only --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "--download-only --dry-run exits with code 0";
assert_contains "${output}" "hf download mlx-community/Qwen4-35B-A3B-oQ4e-mtp --local-dir ${dl_models_dir}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp" "Prints hf download command with shared MODELS_DIR path";

local_model_dir="${TEST_TMP_DIR}/local-custom-model";
mkdir -p "${local_model_dir}";
set +e;
output=$(
  HOME="${run_home}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx -m "${local_model_dir}" --download-only 2>&1
);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Rejects local -m path with --download-only";
assert_contains "${output}" "--download-only" "Local path --download-only error mentions --download-only";

# 13b: HF repo ID path traversal / invalid segment rejection (CWE-22)
for bad_repo in "org/../../etc" "org/.." "org/." "single-segment" "org/repo/extra"; do
  set +e;
  output=$(
    HOME="${run_home}" MODELS_DIR="${dl_models_dir}" HF_BIN="hf" \
    OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
    "${RUN_MODEL}" medium --omlx -m "${bad_repo}" --download-only --dry-run 2>&1
  );
  status=$?;
  set -e;
  assert_exit_code 1 "${status}" "Rejects invalid HF repo ID '${bad_repo}' with exit code 1";
done

# Test 14: Live stubbed omlx run, symlink staging, model_settings.json, idempotency, backup, invalid JSON
echo "Test 14: Live stubbed omlx run, staging symlinks, and model_settings.json";
live_home="${TEST_TMP_DIR}/live-home";
live_models_dir="${TEST_TMP_DIR}/live-models";
live_omlx_home="${live_home}/.omlx";
seed_model_dir="${live_models_dir}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
mkdir -p "${seed_model_dir}" "${live_omlx_home}/run-model-dir" "${live_omlx_home}/models/user-kept";
touch "${seed_model_dir}/.download-complete";
touch "${live_omlx_home}/models/user-kept/KEEP_ME";
ln -s "/tmp/stale-nonexistent-target" "${live_omlx_home}/run-model-dir/stale-model";

cat > "${seed_model_dir}/model.safetensors.index.json" <<'EOF'
{
  "metadata": {},
  "weight_map": {
    "model.layers.0.weight": "model-00001-of-00002.safetensors",
    "mtp.layers.0.weight": "model-00002-of-00002.safetensors"
  }
}
EOF
cat > "${seed_model_dir}/tokenizer_config.json" <<'EOF'
{
  "auto_map": {
    "AutoTokenizer": ["tokenization_qwen.QwenTokenizer", null]
  }
}
EOF

omlx_stub_log="${TEST_TMP_DIR}/omlx-stub.log";
stub_omlx_bin="${TEST_TMP_DIR}/stub-omlx";
cat > "${stub_omlx_bin}" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" > "${omlx_stub_log}";
exit 0;
EOF
chmod +x "${stub_omlx_bin}";

# Pre-seed an existing other model in model_settings.json to verify preservation
cat > "${live_omlx_home}/model_settings.json" <<'EOF'
{
  "version": 4,
  "models": {
    "other-model": {
      "model_alias": "custom/other",
      "max_context_window": 8192
    }
  }
}
EOF

set +e;
output=$(
  HOME="${live_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx -- --headless 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Stubbed live omlx run exits with code 0";

omlx_invoked="$(cat "${omlx_stub_log}")";
assert_contains "${omlx_invoked}" "serve --base-path ${live_omlx_home} --model-dir ${live_omlx_home}/run-model-dir --host 127.0.0.1 --port 8080 --paged-ssd-cache-dir ${live_omlx_home}/cache --hot-cache-max-size 8GB --headless" "Invokes omlx serve with expected flags and extra args on loopback";
assert_not_contains "${omlx_invoked}" "--api-key" "Loopback live run omits --api-key";
assert_exists "${live_omlx_home}/settings.json" "Loopback live run creates settings.json with skip_api_key_verification=true";
set +e;
"${REAL_PYTHON3}" - "${live_omlx_home}/settings.json" <<'PYEOF'
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as f:
    s = json.load(f)
assert s["auth"]["skip_api_key_verification"] is True, s
PYEOF
py_status=$?;
set -e;
assert_exit_code 0 "${py_status}" "Loopback settings.json enables skip_api_key_verification to bypass /admin API-key setup prompt";

assert_not_exists "${live_omlx_home}/run-model-dir/stale-model" "Removes stale symlink in run-model-dir";
assert_exists "${live_omlx_home}/models/user-kept/KEEP_ME" "Preserves user-managed ~/.omlx/models directory";
staged_link="${live_omlx_home}/run-model-dir/Qwen4-35B-A3B-oQ4e-mtp";
assert_exists "${staged_link}" "Creates staging symlink for active model";
staged_target="$(readlink "${staged_link}" 2>/dev/null || echo "")";
if [[ "${staged_target}" == "${seed_model_dir}" ]]; then
  echo "  [PASS] Staging symlink points to shared MODELS_DIR model";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected staging symlink -> '${seed_model_dir}', got '${staged_target}'";
  FAILED=$((FAILED + 1));
fi

# Verify model_settings.json contents
set +e;
"${REAL_PYTHON3}" - "${live_omlx_home}/model_settings.json" <<'PYEOF'
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as f:
    data = json.load(f)

assert data["version"] == 4, f"version={data.get('version')}"
assert data["models"]["other-model"]["model_alias"] == "custom/other"
assert data["models"]["other-model"]["max_context_window"] == 8192

m = data["models"]["Qwen4-35B-A3B-oQ4e-mtp"]
assert m["model_alias"] == "jzaleski/medium", m
assert m["max_context_window"] == 65536, m
assert m["temperature"] == 1.0, m
assert m["top_p"] == 0.95, m
assert m["top_k"] == 20, m
assert m["min_p"] == 0.0, m
assert m["presence_penalty"] == 0.0, m
assert m["repetition_penalty"] == 1.0, m
assert m["mtp_enabled"] is True, m
assert m["trust_remote_code"] is True, m
assert m["thinking_budget_enabled"] is True, m
assert m["thinking_budget_tokens"] == 12288, m
assert m["enable_thinking"] is None, m
assert m["chat_template_kwargs"] == {"reasoning_effort": "high"}, m
PYEOF
py_status=$?;
set -e;
assert_exit_code 0 "${py_status}" "model_settings.json contains expected Qwen4 oMLX settings and preserves other models";

# Remove initial backup from first update so we can test idempotency cleanly
rm -f "${live_omlx_home}"/model_settings.json.bak.*;

# 14b: Idempotent re-run creates NO .bak.*
set +e;
output=$(
  HOME="${live_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Idempotent second omlx run exits with code 0";
bak_count="$(find "${live_omlx_home}" -maxdepth 1 -name 'model_settings.json.bak.*' | wc -l | tr -d ' ')";
if [[ "${bak_count}" == "0" ]]; then
  echo "  [PASS] Idempotent re-run creates no backup file";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected 0 backup files on idempotent re-run, found ${bak_count}";
  FAILED=$((FAILED + 1));
fi

# 14c: Settings change (--thinking-budget 8192 --no-speculative) creates backup and updates values
set +e;
output=$(
  HOME="${live_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx --thinking-budget 8192 --no-speculative 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Modified settings omlx run exits with code 0";
bak_count="$(find "${live_omlx_home}" -maxdepth 1 -name 'model_settings.json.bak.*' | wc -l | tr -d ' ')";
if [[ "${bak_count}" -ge 1 ]]; then
  echo "  [PASS] Settings change creates timestamped backup file";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected backup file when settings changed";
  FAILED=$((FAILED + 1));
fi

set +e;
"${REAL_PYTHON3}" - "${live_omlx_home}/model_settings.json" <<'PYEOF'
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as f:
    data = json.load(f)

m = data["models"]["Qwen4-35B-A3B-oQ4e-mtp"]
assert m["mtp_enabled"] is False, m
assert m["thinking_budget_enabled"] is True, m
assert m["thinking_budget_tokens"] == 8192, m
PYEOF
py_status=$?;
set -e;
assert_exit_code 0 "${py_status}" "Updates mtp_enabled=false and thinking_budget_tokens=8192";

# 14d: --no-reasoning disables thinking and switches model cleanly with local -m (no mtp, no auto_map)
cat > "${local_model_dir}/tokenizer_config.json" <<'EOF'
{
  "model_max_length": 32768
}
EOF
set +e;
output=$(
  HOME="${live_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx -m "${local_model_dir}" --no-reasoning 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Local -m --no-reasoning omlx run exits with code 0";
assert_not_exists "${live_omlx_home}/run-model-dir/Qwen4-35B-A3B-oQ4e-mtp" "Removes previous model symlink when switching to -m";
assert_exists "${live_omlx_home}/run-model-dir/local-custom-model" "Stages symlink for local -m model";

set +e;
"${REAL_PYTHON3}" - "${live_omlx_home}/model_settings.json" <<'PYEOF'
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as f:
    data = json.load(f)

m = data["models"]["local-custom-model"]
assert m["model_alias"] == "jzaleski/medium", m
assert m["mtp_enabled"] is False, m
assert "trust_remote_code" not in m, m
assert m["thinking_budget_enabled"] is False, m
assert m["thinking_budget_tokens"] is None, m
assert m["enable_thinking"] is False, m
assert "chat_template_kwargs" not in m, m
PYEOF
py_status=$?;
set -e;
assert_exit_code 0 "${py_status}" "Local -m --no-reasoning sets enable_thinking=false, thinking_budget_enabled=false, omits trust_remote_code";

# 14e: Invalid JSON in model_settings.json fails fast without overwriting
echo "{ invalid json" > "${live_omlx_home}/model_settings.json";
: > "${omlx_stub_log}";
set +e;
output=$(
  HOME="${live_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx 2>&1
);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Invalid JSON model_settings.json fails fast with exit code 1";
invalid_preserved="$(cat "${live_omlx_home}/model_settings.json")";
assert_contains "${invalid_preserved}" "{ invalid json" "Invalid model_settings.json is not overwritten";
stub_log_after_fail="$(cat "${omlx_stub_log}")";
if [[ -z "${stub_log_after_fail}" ]]; then
  echo "  [PASS] Does not launch omlx serve when model_settings.json is invalid";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected omlx serve not to run on invalid model_settings.json";
  FAILED=$((FAILED + 1));
fi

# 14f: Relative local model paths (-m ./my-local-model, -m .) & relative MODELS_DIR canonicalize to absolute symlinks
rel_home="${TEST_TMP_DIR}/rel-home";
rel_local_model="${TEST_TMP_DIR}/my-local-model";
rel_dot_model="${TEST_TMP_DIR}/dot-local-model";
mkdir -p "${rel_home}" "${rel_local_model}" "${rel_dot_model}";

set +e;
output=$(
  cd "${TEST_TMP_DIR}" && \
  HOME="${rel_home}" OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx -m ./my-local-model 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Relative -m ./my-local-model exits with code 0";
rel_link="${rel_home}/.omlx/run-model-dir/my-local-model";
assert_exists "${rel_link}" "Stages symlink for relative -m ./my-local-model";
rel_target="$(readlink "${rel_link}" 2>/dev/null || echo "")";
if [[ "${rel_target}" == /* && "${rel_target}" == "${rel_local_model}" ]]; then
  echo "  [PASS] Relative -m ./my-local-model symlink resolves to absolute real path (${rel_target})";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected absolute symlink -> '${rel_local_model}', got '${rel_target}'";
  FAILED=$((FAILED + 1));
fi

set +e;
output=$(
  cd "${rel_dot_model}" && \
  HOME="${rel_home}" OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx -m . 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Relative -m . exits with code 0";
dot_link="${rel_home}/.omlx/run-model-dir/dot-local-model";
assert_exists "${dot_link}" "Stages symlink named after canonical dir for -m .";
dot_target="$(readlink "${dot_link}" 2>/dev/null || echo "")";
if [[ "${dot_target}" == /* && "${dot_target}" == "${rel_dot_model}" ]]; then
  echo "  [PASS] Relative -m . symlink resolves to absolute real path (${dot_target})";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected absolute symlink -> '${rel_dot_model}', got '${dot_target}'";
  FAILED=$((FAILED + 1));
fi

# Relative MODELS_DIR for HF model also produces an absolute symlink
rel_models_sub="rel-models-dir";
mkdir -p "${TEST_TMP_DIR}/${rel_models_sub}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
touch "${TEST_TMP_DIR}/${rel_models_sub}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp/.download-complete";
set +e;
output=$(
  cd "${TEST_TMP_DIR}" && \
  HOME="${rel_home}" MODELS_DIR="${rel_models_sub}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Relative MODELS_DIR HF model run exits with code 0";
rel_hf_link="${rel_home}/.omlx/run-model-dir/Qwen4-35B-A3B-oQ4e-mtp";
rel_hf_target="$(readlink "${rel_hf_link}" 2>/dev/null || echo "")";
expected_rel_hf_target="${TEST_TMP_DIR}/${rel_models_sub}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
if [[ "${rel_hf_target}" == /* && "${rel_hf_target}" == "${expected_rel_hf_target}" ]]; then
  echo "  [PASS] Relative MODELS_DIR symlink resolves to absolute real path (${rel_hf_target})";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected absolute symlink -> '${expected_rel_hf_target}', got '${rel_hf_target}'";
  FAILED=$((FAILED + 1));
fi

# 14g: Live non-loopback run updates settings.json (preserving keys, backing up on change) & passes 64-char hex ephemeral --api-key
lan_home="${TEST_TMP_DIR}/lan-home";
lan_omlx_home="${lan_home}/.omlx";
mkdir -p "${lan_omlx_home}";
cat > "${lan_omlx_home}/settings.json" <<'EOF'
{
  "ui": {
    "theme": "dark"
  },
  "auth": {
    "custom_flag": true
  }
}
EOF

: > "${omlx_stub_log}";
set +e;
output=$(
  HOME="${lan_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="0.0.0.0,::" \
  "${RUN_MODEL}" medium --omlx 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Non-loopback live omlx run exits with code 0";

lan_invoked="$(cat "${omlx_stub_log}")";
if echo "${lan_invoked}" | grep -qE -- '--api-key [0-9a-f]{64}'; then
  echo "  [PASS] Non-loopback live run passes 64-char hex ephemeral --api-key";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected 64-char hex --api-key in stub args, got: '${lan_invoked}'";
  FAILED=$((FAILED + 1));
fi

lan_bak_count="$(find "${lan_omlx_home}" -maxdepth 1 -name 'settings.json.bak.*' | wc -l | tr -d ' ')";
if [[ "${lan_bak_count}" -ge 1 ]]; then
  echo "  [PASS] Updating existing settings.json creates timestamped backup";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected settings.json.bak.* when settings.json changed";
  FAILED=$((FAILED + 1));
fi

set +e;
"${REAL_PYTHON3}" - "${lan_omlx_home}/settings.json" <<'PYEOF'
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as f:
    data = json.load(f)

assert data["ui"] == {"theme": "dark"}, data
assert data["auth"]["custom_flag"] is True, data
assert data["auth"]["skip_api_key_verification"] is False, data
assert data["auth"]["allow_unauthenticated_inference"] is True, data
assert "api_key" not in data["auth"], data
PYEOF
py_status=$?;
set -e;
assert_exit_code 0 "${py_status}" "settings.json enables allow_unauthenticated_inference, disables skip_api_key_verification, preserves existing keys";

# 14h: Idempotent second non-loopback run creates NO new settings.json.bak.*
rm -f "${lan_omlx_home}"/settings.json.bak.*;
: > "${omlx_stub_log}";
set +e;
output=$(
  HOME="${lan_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="0.0.0.0" \
  "${RUN_MODEL}" medium --omlx 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Idempotent second non-loopback run exits with code 0";
lan_bak_count="$(find "${lan_omlx_home}" -maxdepth 1 -name 'settings.json.bak.*' | wc -l | tr -d ' ')";
if [[ "${lan_bak_count}" == "0" ]]; then
  echo "  [PASS] Idempotent non-loopback run creates no settings.json backup";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected 0 settings.json backups on idempotent run, found ${lan_bak_count}";
  FAILED=$((FAILED + 1));
fi

# 14i: Live non-loopback via extra_args -- --host 0.0.0.0 (from fresh home without pre-existing settings.json)
lan_extra_home="${TEST_TMP_DIR}/lan-extra-home";
mkdir -p "${lan_extra_home}";
: > "${omlx_stub_log}";
set +e;
output=$(
  HOME="${lan_extra_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx -- --host 0.0.0.0 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Live run with extra_args --host 0.0.0.0 exits with code 0";
lan_extra_invoked="$(cat "${omlx_stub_log}")";
if echo "${lan_extra_invoked}" | grep -qE -- '--api-key [0-9a-f]{64}'; then
  echo "  [PASS] extra_args --host 0.0.0.0 passes 64-char hex ephemeral --api-key";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected 64-char hex --api-key for extra_args --host 0.0.0.0, got: '${lan_extra_invoked}'";
  FAILED=$((FAILED + 1));
fi
assert_exists "${lan_extra_home}/.omlx/settings.json" "Creates settings.json when extra_args specifies non-loopback --host";

# 14j: Existing settings.json auth.api_key and OMLX_API_KEY suppress ephemeral --api-key
cat > "${lan_omlx_home}/settings.json" <<'EOF'
{
  "auth": {
    "api_key": "existing-settings-key",
    "skip_api_key_verification": true,
    "allow_unauthenticated_inference": false
  }
}
EOF
: > "${omlx_stub_log}";
set +e;
output=$(
  HOME="${lan_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="0.0.0.0" \
  "${RUN_MODEL}" medium --omlx 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Non-loopback run with existing auth.api_key in settings.json exits with code 0";
lan_existing_key_invoked="$(cat "${omlx_stub_log}")";
assert_not_contains "${lan_existing_key_invoked}" "--api-key" "Existing settings.json auth.api_key omits ephemeral --api-key";

set +e;
"${REAL_PYTHON3}" - "${lan_omlx_home}/settings.json" <<'PYEOF'
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as f:
    data = json.load(f)

assert data["auth"]["api_key"] == "existing-settings-key", data
assert data["auth"]["skip_api_key_verification"] is False, data
assert data["auth"]["allow_unauthenticated_inference"] is True, data
PYEOF
py_status=$?;
set -e;
assert_exit_code 0 "${py_status}" "Preserves existing auth.api_key while enforcing allow_unauthenticated_inference and skip_api_key_verification";

# OMLX_API_KEY env var on fresh non-loopback home also suppresses ephemeral --api-key
: > "${omlx_stub_log}";
rm -f "${lan_extra_home}/.omlx/settings.json";
set +e;
output=$(
  HOME="${lan_extra_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="0.0.0.0" OMLX_API_KEY="user-env-key" \
  "${RUN_MODEL}" medium --omlx 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Non-loopback run with OMLX_API_KEY exits with code 0";
lan_env_key_invoked="$(cat "${omlx_stub_log}")";
assert_not_contains "${lan_env_key_invoked}" "--api-key" "OMLX_API_KEY omits ephemeral --api-key";

# 14k: Invalid JSON in settings.json on non-loopback live run fails fast without overwriting or launching omlx
echo "{ invalid settings json" > "${lan_omlx_home}/settings.json";
: > "${omlx_stub_log}";
set +e;
output=$(
  HOME="${lan_home}" MODELS_DIR="${live_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  HOST="0.0.0.0" \
  "${RUN_MODEL}" medium --omlx 2>&1
);
status=$?;
set -e;
assert_exit_code 1 "${status}" "Invalid JSON settings.json fails fast with exit code 1";
invalid_settings_preserved="$(cat "${lan_omlx_home}/settings.json")";
assert_contains "${invalid_settings_preserved}" "{ invalid settings json" "Invalid settings.json is not overwritten";
stub_log_after_settings_fail="$(cat "${omlx_stub_log}")";
if [[ -z "${stub_log_after_settings_fail}" ]]; then
  echo "  [PASS] Does not launch omlx serve when settings.json is invalid";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected omlx serve not to run on invalid settings.json";
  FAILED=$((FAILED + 1));
fi

# Test 15: 3-backend coexistence for jzaleski/medium (llama.cpp, --vllm, --omlx)
echo "Test 15: 3-backend coexistence for jzaleski/medium (llama.cpp, --vllm, --omlx)";
coexist_home="${TEST_TMP_DIR}/coexist-home";
coexist_models_dir="${TEST_TMP_DIR}/coexist-models";
coexist_gguf_dir="${coexist_models_dir}/unsloth/Qwen4-35B-A3B-GGUF/UD-Q4_K_XL";
coexist_mlx_dir="${coexist_models_dir}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
mkdir -p "${coexist_home}" "${coexist_gguf_dir}" "${coexist_mlx_dir}/tokenizer-compat";

# Seed GGUF artifacts (2-part split + mmproj)
touch \
  "${coexist_gguf_dir}/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf" \
  "${coexist_gguf_dir}/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf" \
  "${coexist_gguf_dir}/Qwen4-35B-A3B-UD-Q4_K_XL.mmproj";

# Seed MLX / vllm-metal artifacts (including tokenizer-compat/chat_template.jinja)
touch "${coexist_mlx_dir}/.download-complete";
cat > "${coexist_mlx_dir}/config.json" <<'EOF'
{
  "model_type": "qwen4_moe"
}
EOF
cat > "${coexist_mlx_dir}/model.safetensors.index.json" <<'EOF'
{
  "metadata": {},
  "weight_map": {
    "model.layers.0.weight": "model-00001-of-00002.safetensors",
    "mtp.layers.0.weight": "model-00002-of-00002.safetensors"
  }
}
EOF
cat > "${coexist_mlx_dir}/tokenizer_config.json" <<'EOF'
{
  "auto_map": {
    "AutoTokenizer": ["tokenization_qwen.QwenTokenizer", null]
  }
}
EOF
cat > "${coexist_mlx_dir}/tokenizer-compat/chat_template.jinja" <<'EOF'
{{- messages | tojson -}}
EOF

# 15a: llama.cpp dry-run on port 8080
set +e;
output=$(
  env -u OMLX_HOME -u OMLX_MODEL_DIR -u OMLX_CACHE_DIR -u VLLM_CHAT_TEMPLATE \
  HOME="${coexist_home}" MODELS_DIR="${coexist_models_dir}" \
  "${RUN_MODEL}" medium -p 8080 --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Coexistence llama.cpp medium --dry-run exits with code 0";
assert_contains "${output}" "llama-server" "Coexistence llama.cpp resolves llama-server";
assert_contains "${output}" "--port 8080" "Coexistence llama.cpp uses port 8080";
assert_contains "${output}" "--alias jzaleski/medium" "Coexistence llama.cpp uses alias jzaleski/medium";
assert_contains "${output}" "--model ${coexist_gguf_dir}/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf" "Coexistence llama.cpp resolves shared GGUF shard 1";
assert_contains "${output}" "--mmproj ${coexist_gguf_dir}/Qwen4-35B-A3B-UD-Q4_K_XL.mmproj" "Coexistence llama.cpp resolves shared mmproj";
assert_not_contains "${output}" "--api-key" "Coexistence llama.cpp runs keylessly without --api-key";

# 15b: vLLM dry-run on port 8081
set +e;
output=$(
  env -u OMLX_HOME -u OMLX_MODEL_DIR -u OMLX_CACHE_DIR -u VLLM_CHAT_TEMPLATE \
  HOME="${coexist_home}" MODELS_DIR="${coexist_models_dir}" \
  OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 VLLM_UNAME_S=Darwin VLLM_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --vllm -p 8081 --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Coexistence vLLM medium --dry-run exits with code 0";
assert_contains "${output}" "vllm serve" "Coexistence vLLM resolves vllm serve";
assert_contains "${output}" "--port 8081" "Coexistence vLLM uses port 8081";
assert_contains "${output}" "--served-model-name jzaleski/medium" "Coexistence vLLM uses --served-model-name jzaleski/medium";
assert_contains "${output}" "--chat-template ${coexist_mlx_dir}/tokenizer-compat/chat_template.jinja" "Coexistence vLLM uses tokenizer-compat/chat_template.jinja";
assert_not_contains "${output}" "--api-key" "Coexistence vLLM runs keylessly without --api-key";

# 15c: oMLX dry-run on port 8082
set +e;
output=$(
  env -u OMLX_HOME -u OMLX_MODEL_DIR -u OMLX_CACHE_DIR -u VLLM_CHAT_TEMPLATE \
  HOME="${coexist_home}" MODELS_DIR="${coexist_models_dir}" \
  OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx -p 8082 --dry-run 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Coexistence oMLX medium --dry-run exits with code 0";
assert_contains "${output}" "omlx serve" "Coexistence oMLX resolves omlx serve";
assert_contains "${output}" "--port 8082" "Coexistence oMLX uses port 8082";
assert_contains "${output}" "--base-path ${coexist_home}/.omlx" "Coexistence oMLX uses --base-path";
assert_contains "${output}" "--model-dir ${coexist_home}/.omlx/run-model-dir" "Coexistence oMLX uses --model-dir";
assert_not_contains "${output}" "--api-key" "Coexistence oMLX runs keylessly without --api-key";

# 15d: Live stubbed oMLX launch on shared MODELS_DIR with tokenizer-compat present
: > "${omlx_stub_log}";
set +e;
output=$(
  env -u OMLX_HOME -u OMLX_MODEL_DIR -u OMLX_CACHE_DIR -u VLLM_CHAT_TEMPLATE \
  HOME="${coexist_home}" MODELS_DIR="${coexist_models_dir}" \
  OMLX_BIN="${stub_omlx_bin}" OMLX_UNAME_S=Darwin OMLX_UNAME_M=arm64 \
  "${RUN_MODEL}" medium --omlx -p 8082 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Coexistence live stubbed oMLX run exits with code 0";

coexist_omlx_invoked="$(cat "${omlx_stub_log}")";
assert_contains "${coexist_omlx_invoked}" "serve --base-path ${coexist_home}/.omlx --model-dir ${coexist_home}/.omlx/run-model-dir --host 127.0.0.1 --port 8082" "Coexistence live oMLX invokes omlx serve on port 8082";
assert_not_contains "${coexist_omlx_invoked}" "--api-key" "Coexistence live oMLX runs keylessly without --api-key";

coexist_staged_link="${coexist_home}/.omlx/run-model-dir/Qwen4-35B-A3B-oQ4e-mtp";
assert_exists "${coexist_staged_link}" "Coexistence oMLX stages active model symlink";
coexist_staged_target="$(readlink "${coexist_staged_link}" 2>/dev/null || echo "")";
if [[ "${coexist_staged_target}" == "${coexist_mlx_dir}" ]]; then
  echo "  [PASS] Coexistence oMLX staging symlink points to shared MODELS_DIR mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected coexistence staging symlink -> '${coexist_mlx_dir}', got '${coexist_staged_target}'";
  FAILED=$((FAILED + 1));
fi

assert_not_exists "${coexist_home}/.omlx/run-model-dir/tokenizer-compat" "Coexistence oMLX does not stage tokenizer-compat as a separate model";
run_model_dir_entries="$(find "${coexist_home}/.omlx/run-model-dir" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')";
if [[ "${run_model_dir_entries}" == "1" ]]; then
  echo "  [PASS] run-model-dir contains only the active model symlink";
  PASSED=$((PASSED + 1));
else
  echo "  [FAIL] Expected exactly 1 entry in run-model-dir, found ${run_model_dir_entries}";
  FAILED=$((FAILED + 1));
fi

assert_exists "${coexist_mlx_dir}/tokenizer-compat/chat_template.jinja" "Coexistence leaves tokenizer-compat/chat_template.jinja intact";
chat_template_content="$(cat "${coexist_mlx_dir}/tokenizer-compat/chat_template.jinja")";
assert_contains "${chat_template_content}" "{{- messages | tojson -}}" "Coexistence leaves tokenizer-compat/chat_template.jinja content untouched";

set +e;
"${REAL_PYTHON3}" - "${coexist_home}/.omlx/model_settings.json" <<'PYEOF'
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as f:
    data = json.load(f)

assert list(data["models"].keys()) == ["Qwen4-35B-A3B-oQ4e-mtp"], data["models"].keys()
m = data["models"]["Qwen4-35B-A3B-oQ4e-mtp"]
assert m["model_alias"] == "jzaleski/medium", m
assert m["mtp_enabled"] is True, m
assert m["trust_remote_code"] is True, m
PYEOF
py_status=$?;
set -e;
assert_exit_code 0 "${py_status}" "Coexistence oMLX model_settings.json sets model_alias == jzaleski/medium without tokenizer-compat entry";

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
