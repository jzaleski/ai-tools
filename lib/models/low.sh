#!/usr/bin/env bash

set -e;

PROFILE_NAME="low";
PROFILE_ALIAS="jzaleski/low";
PROFILE_BACKENDS="llama.cpp vllm";
PROFILE_DEFAULT_PORT="8080";
PROFILE_DEFAULT_CTX_SIZE="65536";
PROFILE_CAPABILITIES="text,image,tools,reasoning";

profile_resolve_gguf() {
  local quant="${1}";
  hf_repo="unsloth/gemma-4-26B-A4B-it-GGUF";
  num_parts="1";
  mmproj_hf_filename="mmproj-BF16.gguf";
  mtp_hf_filename="MTP/mtp-gemma-4-26B-A4B-it-Q8_0.gguf";

  case "${quant}" in
    2|3|4|5|6|8)
      hf_base="gemma-4-26B-A4B-it-UD-Q${quant}_K_XL.gguf";
      ;;
    *)
      echo "Error: unsupported quantization '${quant}' for low profile." >&2;
      exit 1;
      ;;
  esac

  model="${MODELS_DIR}/${hf_repo}/${hf_base}";
  base_model="${model}";
}

profile_apply_llama_defaults() {
  port="${port:-${PROFILE_DEFAULT_PORT}}";
  temp="${temp:-1.0}";
  top_p="${top_p:-0.95}";
  top_k="${top_k:-64}";
  min_p="${min_p:-0.0}";
  repeat_penalty="${repeat_penalty:-1.0}";
  batch_size="${batch_size:-2048}";
  ubatch_size="${ubatch_size:-512}";
  cache_type_k="${cache_type_k:-q8_0}";
  cache_type_v="${cache_type_v:-q8_0}";
  fit_mode="${fit_mode:-off}";
  reasoning="${reasoning:-off}";
  speculative="${speculative:-false}";
  spec_type="${spec_type:-draft-mtp}";
  draft_max="${draft_max:-2}";
  mmproj_required="${mmproj_required:-true}";

  if [[ "${chat_template_kwargs_cli:-}" != "true" && -z "${chat_template_kwargs}" ]]; then
    if [[ "${reasoning}" == "on" ]]; then
      chat_template_kwargs='{"enable_thinking":true}';
    else
      chat_template_kwargs='{"enable_thinking":false}';
    fi
  fi
}

profile_resolve_vllm() {
  local vllm_os="${1}";
  if [[ "${vllm_os}" == "Darwin" ]]; then
    echo "Error: --vllm for 'low' is only supported on Linux/CUDA (use llama.cpp on macOS)." >&2;
    exit 1;
  fi
  default_vllm_model="unsloth/gemma-4-26B-A4B-it-NVFP4";
  default_gpu_memory_utilization="0.90";
  default_tool_call_parser="gemma4";
  default_reasoning_parser="gemma4";
  default_use_rust_frontend="";
  chat_template_repo="";
  chat_template_file="";
}

profile_append_vllm_flags() {
  local _vllm_os="${1}";
  local _vllm_model="${2}";

  cmd_args+=(
    --enable-prefix-caching
    --disable-flashinfer-autotune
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
}
