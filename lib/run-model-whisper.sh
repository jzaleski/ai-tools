#!/usr/bin/env bash

set -e;

repo_root="${repo_root:-"$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"}";

run_whisper_backend() {
  if [[ "${cli_mode}" == "true" ]]; then
    echo "Error: --cli is not supported for 'transcription'. Transcription runs a persistent Python Whisper HTTP server." >&2;
    exit 1;
  fi
  port="${port:-${PROFILE_DEFAULT_PORT:-8765}}";
  model="${model:-"turbo"}";
  device="${device:-"auto"}";
  local python_bin;
  python_bin="$(find_python)";

  if [[ "${dry_run}" != "true" ]]; then
    if ! command -v "${python_bin}" >/dev/null 2>&1 && [[ ! -x "${python_bin}" ]]; then
      echo "Error: Python 3 not found. Please run bin/configure-python or install python3." >&2;
      exit 1;
    fi
    if ! "${python_bin}" -c "import whisper" >/dev/null 2>&1; then
      echo "Error: Python module 'whisper' not found." >&2;
      echo "Please run bin/bootstrap or install dependencies with: pip install -r requirements.txt" >&2;
      exit 1;
    fi
  fi

  local whisper_script="${repo_root}/lib/whisper_server.py";
  local cmd_args=(
    --host "${host}"
    --port "${port}"
    --model "${model}"
    --device "${device}"
  );
  if [[ -n "${whisper_workers:-}" && "${whisper_workers}" != "1" ]]; then
    cmd_args+=(--workers "${whisper_workers}");
  fi

  local device_lower;
  device_lower="$(printf '%s' "${device}" | tr '[:upper:]' '[:lower:]')";

  local cuda_devices="";
  if [[ -n "${gpus}" ]]; then
    local gpus_lower;
    gpus_lower="$(printf '%s' "${gpus}" | tr '[:upper:]' '[:lower:]')";
    if [[ "${gpus_lower}" != "all" ]]; then
      case "${device_lower}" in
        cuda|cuda:*|auto)
          cuda_devices="$(resolve_gpus "${gpus}")";
          if [[ -n "${cuda_devices}" ]]; then
            export CUDA_VISIBLE_DEVICES="${cuda_devices}";
          fi
          ;;
        *)
          if [[ "${gpus_cli:-}" == "true" ]]; then
            echo "Error: --gpus is only supported when --device is 'cuda' or 'auto' (got '${device}')." >&2;
            exit 1;
          fi
          ;;
      esac
    fi
  fi

  if [[ "${dry_run}" == "true" ]]; then
    if [[ -n "${cuda_devices}" ]]; then
      echo "CUDA_VISIBLE_DEVICES='${cuda_devices}'" "${python_bin}" "${whisper_script}" "${cmd_args[@]}" "${extra_args[@]}";
    else
      echo "${python_bin}" "${whisper_script}" "${cmd_args[@]}" "${extra_args[@]}";
    fi
    exit 0;
  fi

  exec "${python_bin}" "${whisper_script}" "${cmd_args[@]}" "${extra_args[@]}";
}
