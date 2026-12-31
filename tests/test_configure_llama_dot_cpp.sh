#!/usr/bin/env bash

set -e;

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)";
CONFIGURE_LLAMA="${REPO_ROOT}/bin/configure-llama-dot-cpp";

mkdir -p /tmp/opencode;
TEST_TMP_DIR="$(mktemp -d /tmp/opencode/test-configure-llama.XXXXXX)";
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

echo "=== Running bin/configure-llama-dot-cpp Regression Suite ===";

stub_bin="${TEST_TMP_DIR}/stub-bin";
mkdir -p "${stub_bin}";

cat > "${stub_bin}/git" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "${stub_bin}/git";

stub_openssl="${TEST_TMP_DIR}/openssl@3";
mkdir -p "${stub_openssl}/lib" "${stub_openssl}/include";
touch "${stub_openssl}/lib/libcrypto.dylib" "${stub_openssl}/lib/libssl.dylib";

cat > "${stub_bin}/brew" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "--prefix" && "\${2:-}" == "openssl@3" ]]; then
  echo "${stub_openssl}"
  exit 0
fi
exit 1
EOF
chmod +x "${stub_bin}/brew";

cat > "${stub_bin}/cmake" <<'EOF'
#!/usr/bin/env bash
set -e
echo "CMAKE_CALL: $*" >> "${STUB_CMAKE_LOG}"
if [[ "${1:-}" == "-B" ]]; then
  build_dir="${2}"
  if [[ -f "${build_dir}/FORCE_FAIL_ONCE" ]]; then
    rm -f "${build_dir}/FORCE_FAIL_ONCE"
    exit 1
  fi
  mkdir -p "${build_dir}/bin"
  touch "${build_dir}/CMakeCache.txt"
  exit 0
elif [[ "${1:-}" == "--build" ]]; then
  build_dir="${2}"
  mkdir -p "${build_dir}/bin"
  cat > "${build_dir}/bin/llama-server" <<'BIN'
#!/usr/bin/env bash
echo "llama-server stub"
BIN
  cat > "${build_dir}/bin/llama-cli" <<'BIN'
#!/usr/bin/env bash
echo "llama-cli stub"
BIN
  chmod +x "${build_dir}/bin/llama-server" "${build_dir}/bin/llama-cli"
  exit 0
fi
exit 1
EOF
chmod +x "${stub_bin}/cmake";

# Test 1: Stale OpenSSL Cellar path in CMakeCache.txt triggers cache wipe & -DOPENSSL_ROOT_DIR on Darwin
echo "Test 1: stale OpenSSL path in CMakeCache.txt clears build dir";
home1="${TEST_TMP_DIR}/home1";
llama1="${TEST_TMP_DIR}/llama1";
mkdir -p "${home1}" "${llama1}/.git" "${llama1}/build";
touch "${llama1}/build/STALE_MARKER";
cat > "${llama1}/build/CMakeCache.txt" <<EOF
OPENSSL_CRYPTO_LIBRARY:FILEPATH=${TEST_TMP_DIR}/missing-cellar/3.5.9/lib/libcrypto.dylib
OPENSSL_SSL_LIBRARY:FILEPATH=${TEST_TMP_DIR}/missing-cellar/3.5.9/lib/libssl.dylib
EOF
cmake_log1="${TEST_TMP_DIR}/cmake1.log";
: > "${cmake_log1}";
set +e;
output=$(
  HOME="${home1}" EXTENDED_BOOTSTRAP=true LLAMA_CPP_DIR="${llama1}" \
  PATH="${stub_bin}:${PATH}" STUB_CMAKE_LOG="${cmake_log1}" \
  "${CONFIGURE_LLAMA}" 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 after clearing stale OpenSSL cache";
assert_contains "${output}" "Detected stale CMake OpenSSL cache entry" "Logs stale CMake OpenSSL cache notice";
assert_not_exists "${llama1}/build/STALE_MARKER" "Removes stale build directory before configuring";
assert_exists "${home1}/.local/bin/llama-server" "Installs llama-server symlink";
assert_exists "${home1}/.local/bin/llama-cli" "Installs llama-cli symlink";
if [[ "$(uname -s)" == "Darwin" ]]; then
  assert_contains "$(cat "${cmake_log1}")" "-DOPENSSL_ROOT_DIR=${stub_openssl}" "Passes -DOPENSSL_ROOT_DIR on Darwin";
fi

# Test 2: Valid CMakeCache.txt preserves existing build dir
echo "Test 2: valid OpenSSL cache preserves build dir";
touch "${llama1}/build/KEEP_MARKER";
cat > "${llama1}/build/CMakeCache.txt" <<EOF
OPENSSL_CRYPTO_LIBRARY:FILEPATH=${stub_openssl}/lib/libcrypto.dylib
OPENSSL_SSL_LIBRARY:FILEPATH=${stub_openssl}/lib/libssl.dylib
OPENSSL_INCLUDE_DIR:PATH=${stub_openssl}/include
EOF
cmake_log2="${TEST_TMP_DIR}/cmake2.log";
: > "${cmake_log2}";
set +e;
output=$(
  HOME="${home1}" EXTENDED_BOOTSTRAP=true LLAMA_CPP_DIR="${llama1}" \
  PATH="${stub_bin}:${PATH}" STUB_CMAKE_LOG="${cmake_log2}" \
  "${CONFIGURE_LLAMA}" 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 with valid cache";
assert_exists "${llama1}/build/KEEP_MARKER" "Preserves incremental build directory when cache paths exist";

# Test 3: CMake configure failure clears build dir and retries once
echo "Test 3: CMake configure failure clears build dir and retries";
touch "${llama1}/build/FORCE_FAIL_ONCE";
cmake_log3="${TEST_TMP_DIR}/cmake3.log";
: > "${cmake_log3}";
set +e;
output=$(
  HOME="${home1}" EXTENDED_BOOTSTRAP=true LLAMA_CPP_DIR="${llama1}" \
  PATH="${stub_bin}:${PATH}" STUB_CMAKE_LOG="${cmake_log3}" \
  "${CONFIGURE_LLAMA}" 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Recovers on configure retry after clearing build dir";
assert_contains "${output}" "CMake configure failed with existing build cache" "Logs retry notice after configure failure";
assert_not_exists "${llama1}/build/KEEP_MARKER" "Cleared stale build dir on retry";

# Test 4: Linux/CUDA targets CMAKE_CUDA_ARCHITECTURES across all installed GPUs
echo "Test 4: Linux/CUDA compiles kernels for all installed GPU compute capabilities";
cuda_stub_bin="${TEST_TMP_DIR}/cuda-stub-bin";
mkdir -p "${cuda_stub_bin}";
cp "${stub_bin}/git" "${stub_bin}/cmake" "${cuda_stub_bin}/";
cat > "${cuda_stub_bin}/uname" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "-m" || "${1:-}" == "-p" ]]; then
  echo "x86_64"
else
  echo "Linux"
fi
EOF
cat > "${cuda_stub_bin}/nvidia-smi" <<'EOF'
#!/usr/bin/env bash
echo "7.5"
echo "12.0"
EOF
chmod +x "${cuda_stub_bin}/uname" "${cuda_stub_bin}/nvidia-smi";

home_cuda="${TEST_TMP_DIR}/home-cuda";
llama_cuda="${TEST_TMP_DIR}/llama-cuda";
mkdir -p "${home_cuda}" "${llama_cuda}/.git";
cmake_log_cuda="${TEST_TMP_DIR}/cmake-cuda.log";
: > "${cmake_log_cuda}";
set +e;
output=$(
  HOME="${home_cuda}" EXTENDED_BOOTSTRAP=true LLAMA_CPP_DIR="${llama_cuda}" \
  NVIDIA_SMI="${cuda_stub_bin}/nvidia-smi" \
  PATH="${cuda_stub_bin}:${PATH}" STUB_CMAKE_LOG="${cmake_log_cuda}" \
  "${CONFIGURE_LLAMA}" 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 on Linux/CUDA multi-GPU";
assert_contains "${output}" "Targeting CUDA architectures: 75;120" "Logs combined CUDA architectures";
assert_contains "$(cat "${cmake_log_cuda}")" "-DGGML_CUDA=ON" "Enables GGML_CUDA";
assert_contains "$(cat "${cmake_log_cuda}")" "-DCMAKE_CUDA_ARCHITECTURES=75;120" "Passes -DCMAKE_CUDA_ARCHITECTURES=75;120 to CMake";

# Test 5: Invalid/non-numeric nvidia-smi compute_cap output falls back cleanly
echo "Test 5: invalid nvidia-smi compute_cap falls back without bogus CMAKE_CUDA_ARCHITECTURES";
cat > "${cuda_stub_bin}/nvidia-smi" <<'EOF'
#!/usr/bin/env bash
echo "[N/A]"
echo "Failed to initialize NVML"
exit 1
EOF
chmod +x "${cuda_stub_bin}/nvidia-smi";
cmake_log_cuda_bad="${TEST_TMP_DIR}/cmake-cuda-bad.log";
: > "${cmake_log_cuda_bad}";
set +e;
output=$(
  HOME="${home_cuda}" EXTENDED_BOOTSTRAP=true LLAMA_CPP_DIR="${llama_cuda}" \
  NVIDIA_SMI="${cuda_stub_bin}/nvidia-smi" \
  PATH="${cuda_stub_bin}:${PATH}" STUB_CMAKE_LOG="${cmake_log_cuda_bad}" \
  "${CONFIGURE_LLAMA}" 2>&1
);
status=$?;
set -e;
assert_exit_code 0 "${status}" "Exits with code 0 when nvidia-smi query fails";
assert_contains "$(cat "${cmake_log_cuda_bad}")" "-DGGML_CUDA=ON" "Still enables GGML_CUDA";
if grep -qF -- "-DCMAKE_CUDA_ARCHITECTURES" "${cmake_log_cuda_bad}"; then
  echo "  [FAIL] Should not pass -DCMAKE_CUDA_ARCHITECTURES on invalid nvidia-smi output";
  FAILED=$((FAILED + 1));
else
  echo "  [PASS] Omits -DCMAKE_CUDA_ARCHITECTURES on invalid nvidia-smi output";
  PASSED=$((PASSED + 1));
fi

echo "";
echo "=== Test Summary ===";
echo "Passed: ${PASSED}";
echo "Failed: ${FAILED}";

if [[ "${FAILED}" -gt 0 ]]; then
  exit 1;
fi
