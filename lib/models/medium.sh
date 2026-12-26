#!/usr/bin/env bash

set -e;

PROFILE_NAME="medium";
PROFILE_ALIAS="jzaleski/medium";
PROFILE_BACKENDS="llama.cpp vllm omlx";
PROFILE_DEFAULT_PORT="8080";
PROFILE_DEFAULT_CTX_SIZE="65536";
PROFILE_CAPABILITIES="text,image,tools,reasoning";

profile_resolve_gguf() {
  local quant="${1}";
  hf_repo="unsloth/Qwen4-35B-A3B-GGUF";
  num_parts="2";
  mmproj_hf_filename="mmproj-BF16.gguf";
  mtp_hf_filename="MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf";

  case "${quant}" in
    2|3|4|5|6|8)
      hf_base="UD-Q${quant}_K_XL/Qwen4-35B-A3B-UD-Q${quant}_K_XL.gguf";
      ;;
    *)
      echo "Error: unsupported quantization '${quant}' for medium profile." >&2;
      exit 1;
      ;;
  esac

  base_model="${MODELS_DIR}/${hf_repo}/${hf_base}";
  model="${base_model%.gguf}-00001-of-$(printf "%05d" "${num_parts}").gguf";
}

profile_apply_llama_defaults() {
  port="${port:-${PROFILE_DEFAULT_PORT}}";
  temp="${temp:-1.0}";
  top_k="${top_k:-20}";
  top_p="${top_p:-0.95}";
  min_p="${min_p:-0.0}";
  presence_penalty="${presence_penalty:-0.0}";
  repeat_penalty="${repeat_penalty:-1.0}";
  batch_size="${batch_size:-2048}";
  ubatch_size="${ubatch_size:-512}";
  cache_type_k="${cache_type_k:-f16}";
  cache_type_v="${cache_type_v:-f16}";
  lazy_mode="${lazy_mode:-off}";
  reasoning="${reasoning:-on}";
  reasoning_effort="${reasoning_effort:-high}";
  speculative="${speculative:-true}";
  spec_type="${spec_type:-draft-mtp}";
  draft_max="${draft_max:-2}";
  mmproj_required="${mmproj_required:-true}";

  if [[ "${chat_template_kwargs_cli:-}" != "true" && -z "${chat_template_kwargs}" ]]; then
    if [[ "${reasoning}" != "off" ]]; then
      chat_template_kwargs="{\"reasoning_effort\":\"${reasoning_effort}\"}";
    fi
  fi
}

profile_resolve_vllm() {
  local vllm_os="${1}";
  if [[ "${vllm_os}" == "Darwin" ]]; then
    default_vllm_model="mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
    default_gpu_memory_utilization="0.60";
    default_tool_call_parser="qwen3_coder";
    default_reasoning_parser="qwen3";
    default_use_rust_frontend="";
    chat_template_repo="Qwen/Qwen4-35B-A3B";
    chat_template_file="tokenizer-compat/chat_template.jinja";
  else
    default_vllm_model="primitive-ai/Qwen4-35B-A3B-NVFP4A16";
    default_gpu_memory_utilization="0.75";
    default_tool_call_parser="qwen4";
    default_reasoning_parser="qwen4";
    default_use_rust_frontend="1";
    chat_template_repo="";
    chat_template_file="";
  fi
}

profile_append_vllm_flags() {
  local vllm_os="${1}";
  local vllm_model="${2}";

  if [[ "${vllm_os}" == "Darwin" ]]; then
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
    return 0;
  fi

  case "${vllm_model}" in
    Qwen/Qwen4-35B-A3B-FP8|*/Qwen/Qwen4-35B-A3B-FP8|primitive-ai/Qwen4-35B-A3B-NVFP4A16|*/primitive-ai/Qwen4-35B-A3B-NVFP4A16)
      local vllm_mtp_tokens="${draft_max:-"3"}";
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
      );
      if [[ "${vllm_model}" == *primitive-ai/Qwen4-35B-A3B-NVFP4A16* ]]; then
        cmd_args+=(--quantization-config '{"targets":{"*lm_head":{"weight":"int4_per_group_32_asym"}}}');
      fi
      cmd_args+=(
        --enable-auto-tool-choice
        --tool-call-parser "${vllm_tool_call_parser}"
        --reasoning-parser "${vllm_reasoning_parser}"
      );
      if [[ "${speculative}" != "false" ]]; then
        cmd_args+=(--speculative-config "{\"method\":\"mtp\",\"num_speculative_tokens\":${vllm_mtp_tokens},\"index_share_for_mtp_iteration\":true}");
      fi
      ;;
    *)
      cmd_args+=(
        --enable-prefix-caching
        --tensor-parallel-size 1
        --max-model-len "${vllm_ctx_size}"
        --gpu-memory-utilization "${gpu_memory_utilization}"
        --enable-auto-tool-choice
        --tool-call-parser "${vllm_tool_call_parser}"
        --reasoning-parser "${vllm_reasoning_parser}"
      );
      ;;
  esac

  if [[ -n "${chat_template_path}" ]]; then
    cmd_args+=(--chat-template "${chat_template_path}");
  fi
}

profile_resolve_omlx() {
  default_omlx_model="mlx-community/Qwen4-35B-A3B-oQ4e-mtp";
  default_thinking_budget="12288";
  default_hot_cache_max_size="8GB";
}

profile_apply_omlx_defaults() {
  port="${port:-${PROFILE_DEFAULT_PORT}}";
  temp="${temp:-1.0}";
  top_k="${top_k:-20}";
  top_p="${top_p:-0.95}";
  min_p="${min_p:-0.0}";
  presence_penalty="${presence_penalty:-0.0}";
  repeat_penalty="${repeat_penalty:-1.0}";
  reasoning="${reasoning:-on}";
  reasoning_effort="${reasoning_effort:-high}";
  thinking_budget="${thinking_budget:-${default_thinking_budget}}";
  hot_cache_max_size="${hot_cache_max_size:-${default_hot_cache_max_size}}";

  if [[ "${chat_template_kwargs_cli:-}" != "true" && -z "${chat_template_kwargs}" ]]; then
    if [[ "${reasoning}" != "off" ]]; then
      chat_template_kwargs="{\"reasoning_effort\":\"${reasoning_effort}\"}";
    fi
  fi
}
