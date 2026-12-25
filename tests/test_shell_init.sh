#!/usr/bin/env bash

set -e;

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)";

PASSED=0;
FAILED=0;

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

echo "=== Running Shell Init Exit-Code Test Harness ===";

tmp_home="$(mktemp -d)";
trap 'rm -rf "${tmp_home}"' EXIT;

mkdir -p "${tmp_home}/bin" "${tmp_home}/.local/bin";

# Test 1: Sourcing home/.jzaleskirc twice with JZALESKI_BASE_PATH="$PATH" exits 0 in bash and zsh
echo "Test 1: home/.jzaleskirc exits 0 on first and repeated source";
for sh_bin in bash zsh; do
  if ! command -v "${sh_bin}" >/dev/null 2>&1; then
    continue;
  fi
  set +e;
  HOME="${tmp_home}" "${sh_bin}" -c "JZALESKI_BASE_PATH=\"\$PATH\" source '${REPO_ROOT}/home/.jzaleskirc'; rc1=\$?; JZALESKI_BASE_PATH=\"\$PATH\" source '${REPO_ROOT}/home/.jzaleskirc'; rc2=\$?; exit \$((rc1 != 0 || rc2 != 0 ? 1 : 0))" 2>/dev/null;
  status=$?;
  set -e;
  assert_exit_code 0 "${status}" "${sh_bin}: sourcing home/.jzaleskirc twice exits 0";
done

# Test 2: Sourcing rc3/rc4/rc5 scripts exits 0 when optional dirs are absent
echo "Test 2: rc3/rc4/rc5 init scripts exit 0 when optional dirs are absent";
for init_rel in \
  "home/.jzaleski/init/rc3/cuda.bash" \
  "home/.jzaleski/init/rc4/pyenv.bash" \
  "home/.jzaleski/init/rc5/opencode.bash"; do
  for sh_bin in bash zsh; do
    if ! command -v "${sh_bin}" >/dev/null 2>&1; then
      continue;
    fi
    set +e;
    HOME="${tmp_home}" PATH="/usr/bin:/bin" "${sh_bin}" -c "source '${REPO_ROOT}/${init_rel}'" >/dev/null 2>&1;
    status=$?;
    set -e;
    assert_exit_code 0 "${status}" "${sh_bin}: sourcing ${init_rel} exits 0";
  done
done

# Test 3: bin/ scripts do not append failing '[[ -e "$HOME/.jzaleskirc" ]] &&' snippet
echo "Test 3: bin/ bootstrap & configure scripts use 'if [ -e ... ]' instead of '&&' short-circuit";
for script in \
  "bin/bootstrap" \
  "bin/configure-python" \
  "bin/configure-opencode" \
  "bin/configure-llama-dot-cpp" \
  "bin/configure-vllm"; do
  set +e;
  grep -Fq '[[ -e \"\$HOME/.jzaleskirc\" ]] &&' "${REPO_ROOT}/${script}";
  has_bad=$?;
  grep -Fq 'if [ -e \"\$HOME/.jzaleskirc\" ]; then' "${REPO_ROOT}/${script}";
  has_good=$?;
  set -e;
  assert_exit_code 1 "${has_bad}" "${script}: omits '[[ -e ... ]] &&' short-circuit";
  assert_exit_code 0 "${has_good}" "${script}: uses 'if [ -e \"\$HOME/.jzaleskirc\" ]; then' guard";
done

echo "";
echo "=== Test Summary ===";
echo "Passed: ${PASSED}";
echo "Failed: ${FAILED}";

if [[ "${FAILED}" -gt 0 ]]; then
  exit 1;
fi

exit 0;
