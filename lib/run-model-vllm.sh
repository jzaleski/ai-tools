#!/usr/bin/env bash

set -e;

repo_root="${repo_root:-"$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"}";
VLLM_VENV_DIR="${VLLM_VENV_DIR:-"$HOME/.local/share/vllm/venv"}";
VLLM_VENV_DIR="${VLLM_VENV_DIR/#\~/$HOME}";

find_vllm() {
  if [[ -x "$HOME/.local/bin/vllm" ]]; then
    echo "$HOME/.local/bin/vllm";
  elif [[ -x "${VLLM_VENV_DIR}/bin/vllm" ]]; then
    echo "${VLLM_VENV_DIR}/bin/vllm";
  elif [[ -x "/usr/local/bin/vllm" ]]; then
    echo "/usr/local/bin/vllm";
  elif [[ -x "/opt/homebrew/bin/vllm" ]]; then
    echo "/opt/homebrew/bin/vllm";
  elif command -v vllm >/dev/null 2>&1; then
    command -v vllm;
  else
    echo "vllm";
  fi
}

find_hf() {
  if command -v hf >/dev/null 2>&1; then
    command -v hf;
  elif command -v pyenv >/dev/null 2>&1 && pyenv which hf >/dev/null 2>&1; then
    pyenv which hf;
  elif [[ -x "$HOME/.local/bin/hf" ]]; then
    echo "$HOME/.local/bin/hf";
  elif [[ -x "${VLLM_VENV_DIR}/bin/hf" ]]; then
    echo "${VLLM_VENV_DIR}/bin/hf";
  else
    echo "hf";
  fi
}

run_vllm_backend() {
  local vllm_os="${VLLM_UNAME_S:-"$(uname -s 2>/dev/null || echo "unknown")"}";
  local vllm_arch="${VLLM_UNAME_M:-"$(uname -m 2>/dev/null || echo "unknown")"}";

  if [[ "${vllm_os}" == "Darwin" && "${vllm_arch}" != "arm64" ]]; then
    echo "Error: --vllm on macOS requires Apple Silicon (arm64; detected ${vllm_arch})." >&2;
    exit 1;
  fi

  VLLM_BIN="${VLLM_BIN:-"$(find_vllm)"}";
  HF_BIN="${HF_BIN:-"$(find_hf)"}";
  port="${port:-${PORT:-8080}}";
  local alias_name="jzaleski/multi";
  local vllm_ctx_size="${ctx_size}";

  if [[ "${host}" == "0.0.0.0,::" || "${host}" == "::,0.0.0.0" ]]; then
    echo "Notice: normalizing HOST='${host}' to '::' for vLLM dual-stack bind." >&2;
    host="::";
  fi

  if [[ "${dry_run}" != "true" && "${download_only}" != "true" ]]; then
    if ! command -v "${VLLM_BIN}" >/dev/null 2>&1 && [[ ! -x "${VLLM_BIN}" ]]; then
      echo "Error: vllm not found. Please run: EXTENDED_BOOTSTRAP=true bin/configure-vllm" >&2;
      exit 1;
    fi
  fi

  local using_default_model="false";
  local default_vllm_model="primitive-ai/Qwen4-35B-A3B-NVFP4A16";
  if [[ "${vllm_os}" == "Darwin" ]]; then
    default_vllm_model="mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
  fi

  local vllm_model="${model}";
  if [[ -z "${vllm_model}" ]]; then
    vllm_model="${default_vllm_model}";
    using_default_model="true";
  fi

  local is_local_model="false";
  if [[ "${vllm_model}" == /* || "${vllm_model}" == ./* || "${vllm_model}" == ../* || "${vllm_model}" == "~"* || -d "${vllm_model}" ]]; then
    is_local_model="true";
  fi

  local local_model_dir;
  if [[ "${is_local_model}" == "true" ]]; then
    local_model_dir="${vllm_model/#\~/$HOME}";
    if [[ "${download_only}" == "true" ]]; then
      echo "Error: --download-only cannot be used with a local model directory ('${local_model_dir}')." >&2;
      exit 1;
    fi
    if [[ "${dry_run}" != "true" && ! -d "${local_model_dir}" ]]; then
      echo "Error: local model directory not found: ${local_model_dir}" >&2;
      exit 1;
    fi
  else
    local_model_dir="${MODELS_DIR}/${vllm_model}";
  fi

  local chat_template_repo="Qwen/Qwen4-35B-A3B";
  local chat_template_file="tokenizer-compat/chat_template.jinja";
  local chat_template_path="";
  local need_template_download="false";

  if [[ -n "${VLLM_CHAT_TEMPLATE:-}" ]]; then
    chat_template_path="${VLLM_CHAT_TEMPLATE/#\~/$HOME}";
  elif [[ "${vllm_os}" == "Darwin" && "${using_default_model}" == "true" ]]; then
    chat_template_path="${local_model_dir}/${chat_template_file}";
    need_template_download="true";
  fi

  if [[ "${is_local_model}" != "true" ]]; then
    local sentinel="${local_model_dir}/.download-complete";
    local need_model_download="false";
    local need_template_fetch="false";

    if [[ "${download_only}" == "true" || ! -f "${sentinel}" ]]; then
      need_model_download="true";
    fi
    if [[ "${vllm_os}" == "Darwin" && "${need_template_download}" == "true" ]] && [[ "${download_only}" == "true" || ! -f "${chat_template_path}" ]]; then
      need_template_fetch="true";
    fi

    if [[ "${dry_run}" != "true" ]] && [[ "${need_model_download}" == "true" || "${need_template_fetch}" == "true" ]]; then
      if ! command -v "${HF_BIN}" >/dev/null 2>&1 && [[ ! -x "${HF_BIN}" ]]; then
        echo "Error: Hugging Face CLI ('hf') not found." >&2;
        echo "Please run bin/configure-python or install dependencies with: pip install -r requirements.txt" >&2;
        exit 1;
      fi
      if [[ "${need_model_download}" == "true" ]]; then
        echo "Downloading ${vllm_model} -> ${local_model_dir} ...";
        "${HF_BIN}" download "${vllm_model}" --local-dir "${local_model_dir}" || {
          echo "Error: Hugging Face model download failed for '${vllm_model}'." >&2;
          exit 1;
        };
      fi
      if [[ "${need_template_fetch}" == "true" ]]; then
        echo "Downloading ${chat_template_repo}/${chat_template_file} -> ${local_model_dir} ...";
        "${HF_BIN}" download "${chat_template_repo}" "${chat_template_file}" --local-dir "${local_model_dir}" || {
          echo "Error: Hugging Face chat template download failed for '${chat_template_repo}/${chat_template_file}'." >&2;
          exit 1;
        };
      fi
      if [[ "${need_model_download}" == "true" ]]; then
        touch "${sentinel}";
      fi
    fi

    if [[ "${download_only}" == "true" ]]; then
      if [[ "${dry_run}" == "true" ]]; then
        echo "${HF_BIN}" download "${vllm_model}" --local-dir "${local_model_dir}";
        if [[ "${vllm_os}" == "Darwin" && "${need_template_download}" == "true" ]]; then
          echo "${HF_BIN}" download "${chat_template_repo}" "${chat_template_file}" --local-dir "${local_model_dir}";
        fi
      fi
      exit 0;
    fi
  fi

  if [[ "${vllm_os}" == "Darwin" && -z "${chat_template_path}" && "${using_default_model}" == "false" && -z "${VLLM_CHAT_TEMPLATE:-}" ]]; then
    if [[ -f "${local_model_dir}/chat_template.jinja" ]]; then
      chat_template_path="${local_model_dir}/chat_template.jinja";
    elif [[ -f "${local_model_dir}/${chat_template_file}" ]]; then
      chat_template_path="${local_model_dir}/${chat_template_file}";
    fi
  fi

  local vllm_engine_ready_timeout_s="${VLLM_ENGINE_READY_TIMEOUT_S:-"1800"}";
  local vllm_use_rust_frontend;
  local vllm_tool_call_parser;
  local vllm_reasoning_parser;

  local cmd_args=(
    serve "${local_model_dir}"
    --served-model-name "${alias_name}"
    --host "${host}"
    --port "${port}"
    --trust-remote-code
  );

  if [[ "${vllm_os}" == "Darwin" ]]; then
    vllm_tool_call_parser="${VLLM_TOOL_CALL_PARSER:-"qwen3_coder"}";
    vllm_reasoning_parser="${VLLM_REASONING_PARSER:-"qwen3"}";
    vllm_use_rust_frontend="${VLLM_USE_RUST_FRONTEND:-""}";

    cmd_args+=(
      --tensor-parallel-size 1
      --max-model-len "${vllm_ctx_size}"
      --gpu-memory-utilization "${gpu_memory_utilization}"
      --enable-auto-tool-choice
      --tool-call-parser "${vllm_tool_call_parser}"
      --reasoning-parser "${vllm_reasoning_parser}"
    );
    if [[ -n "${chat_template_path}" ]]; then
      cmd_args+=(--chat-template "${chat_template_path}");
    fi
  else
    vllm_tool_call_parser="${VLLM_TOOL_CALL_PARSER:-"qwen4"}";
    vllm_reasoning_parser="${VLLM_REASONING_PARSER:-"qwen4"}";
    vllm_use_rust_frontend="${VLLM_USE_RUST_FRONTEND:-"1"}";
    vllm_mtp_tokens="${draft_max:-"3"}";

    local mtp_int_re='^[1-9][0-9]*$';
    if [[ "${speculative}" != "false" && ! "${vllm_mtp_tokens}" =~ ${mtp_int_re} ]]; then
      echo "Error: --draft-max must be a positive integer for --vllm (got '${vllm_mtp_tokens}')." >&2;
      exit 1;
    fi

    cmd_args+=(
      --enable-prefix-caching
      --tensor-parallel-size 1
      --max-model-len "${vllm_ctx_size}"
      --disable-flashinfer-autotune
      --kv-cache-dtype nvfp4
      --attention-config.indexer_kv_dtype fp8
      --gpu-memory-utilization "${gpu_memory_utilization}"
      --quantization-config '{"targets":{"*lm_head":{"weight":"int4_per_group_32_asym"}}}'
      --enable-auto-tool-choice
      --tool-call-parser "${vllm_tool_call_parser}"
      --reasoning-parser "${vllm_reasoning_parser}"
    );
    if [[ "${speculative}" != "false" ]]; then
      cmd_args+=(--speculative-config "{\"method\":\"mtp\",\"num_speculative_tokens\":${vllm_mtp_tokens},\"index_share_for_mtp_iteration\":true}");
    fi
    if [[ -n "${chat_template_path}" ]]; then
      cmd_args+=(--chat-template "${chat_template_path}");
    fi
  fi

  if [[ "${dry_run}" == "true" ]]; then
    if [[ -n "${vllm_use_rust_frontend}" ]]; then
      echo "VLLM_USE_RUST_FRONTEND=${vllm_use_rust_frontend}" "VLLM_ENGINE_READY_TIMEOUT_S=${vllm_engine_ready_timeout_s}" "${VLLM_BIN}" "${cmd_args[@]}" "${extra_args[@]}";
    else
      echo "VLLM_ENGINE_READY_TIMEOUT_S=${vllm_engine_ready_timeout_s}" "${VLLM_BIN}" "${cmd_args[@]}" "${extra_args[@]}";
    fi
    exit 0;
  fi

  if [[ -n "${vllm_use_rust_frontend}" ]]; then
    VLLM_USE_RUST_FRONTEND="${vllm_use_rust_frontend}" \
    VLLM_ENGINE_READY_TIMEOUT_S="${vllm_engine_ready_timeout_s}" \
    exec "${VLLM_BIN}" "${cmd_args[@]}" "${extra_args[@]}";
  fi

  VLLM_ENGINE_READY_TIMEOUT_S="${vllm_engine_ready_timeout_s}" \
  exec "${VLLM_BIN}" "${cmd_args[@]}" "${extra_args[@]}";
}
