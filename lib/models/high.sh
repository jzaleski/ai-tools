#!/usr/bin/env bash

set -e;

PROFILE_NAME="high";
PROFILE_ALIAS="jzaleski/high";
PROFILE_BACKENDS="llama.cpp";
PROFILE_DEFAULT_PORT="8080";
PROFILE_DEFAULT_CTX_SIZE="65536";
PROFILE_CAPABILITIES="text,image,tools,reasoning";
PROFILE_SUPPORTED_FAMILIES="glm deepseek";
PROFILE_DEFAULT_FAMILY="glm";

profile_resolve_gguf() {
  local quant="${1}";
  local active_family="${family:-${PROFILE_DEFAULT_FAMILY}}";

  case "${active_family}" in
    glm)
      hf_repo="unsloth/GLM-5.3-Flash-GGUF";
      mmproj_hf_filename="mmproj-BF16.gguf";
      mtp_hf_filename="";

      case "${quant}" in
        2)
          num_parts="4";
          hf_base="UD-Q2_K_XL/GLM-5.3-Flash-UD-Q2_K_XL.gguf";
          ;;
        3)
          num_parts="4";
          hf_base="UD-Q3_K_XL/GLM-5.3-Flash-UD-Q3_K_XL.gguf";
          ;;
        4)
          num_parts="6";
          hf_base="UD-Q4_K_XL/GLM-5.3-Flash-UD-Q4_K_XL.gguf";
          ;;
        5)
          num_parts="6";
          hf_base="UD-Q5_K_XL/GLM-5.3-Flash-UD-Q5_K_XL.gguf";
          ;;
        6)
          num_parts="7";
          hf_base="UD-Q6_K_XL/GLM-5.3-Flash-UD-Q6_K_XL.gguf";
          ;;
        8)
          num_parts="8";
          hf_base="Q8_0/GLM-5.3-Flash-Q8_0.gguf";
          ;;
        *)
          echo "Error: unsupported quantization '${quant}' for high profile." >&2;
          exit 1;
          ;;
      esac
      ;;
    deepseek)
      hf_repo="unsloth/DeepSeek-V4.1-Flash-1214-GGUF";
      mmproj_hf_filename="mmproj-BF16.gguf";
      mtp_hf_filename="";

      case "${quant}" in
        2)
          num_parts="7";
          hf_base="UD-Q2_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q2_K_XL.gguf";
          ;;
        3)
          num_parts="8";
          hf_base="UD-Q3_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q3_K_XL.gguf";
          ;;
        4)
          num_parts="9";
          hf_base="UD-Q4_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL.gguf";
          ;;
        8)
          num_parts="9";
          hf_base="Q8_0/DeepSeek-V4.1-Flash-1214-Q8_0.gguf";
          ;;
        5|6|*)
          echo "Error: unsupported quantization '${quant}' for high profile (family 'deepseek'). Supported: 2, 3, 4, 8." >&2;
          exit 1;
          ;;
      esac
      ;;
    *)
      echo "Error: unsupported family '${active_family}' for high profile." >&2;
      exit 1;
      ;;
  esac

  base_model="${MODELS_DIR}/${hf_repo}/${hf_base}";
  model="${base_model%.gguf}-00001-of-$(printf "%05d" "${num_parts}").gguf";
}

profile_apply_llama_defaults() {
  local active_family="${family:-${PROFILE_DEFAULT_FAMILY}}";

  case "${active_family}" in
    glm)
      port="${port:-${PROFILE_DEFAULT_PORT}}";
      threads="${threads:-24}";
      temp="${temp:-1.0}";
      top_p="${top_p:-0.95}";
      top_k="${top_k:--1}";
      min_p="${min_p:-0.0}";
      repeat_penalty="${repeat_penalty:-1.0}";
      batch_size="${batch_size:-2048}";
      ubatch_size="${ubatch_size:-2048}";
      cache_type_k="${cache_type_k:-f16}";
      cache_type_v="${cache_type_v:-f16}";
      lazy_mode="${lazy_mode:-off}";
      fit_mode="${fit_mode:-off}";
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
      ;;
    deepseek)
      port="${port:-${PROFILE_DEFAULT_PORT}}";
      threads="${threads:-24}";
      temp="${temp:-1.0}";
      top_p="${top_p:-1.0}";
      top_k="${top_k:-0}";
      min_p="${min_p:-0.0}";
      repeat_penalty="${repeat_penalty:-1.0}";
      batch_size="${batch_size:-2048}";
      ubatch_size="${ubatch_size:-2048}";
      cache_type_k="${cache_type_k:-f16}";
      cache_type_v="${cache_type_v:-f16}";
      lazy_mode="${lazy_mode:-on}";
      fit_mode="${fit_mode:-off}";
      if [[ "${override_tensor_cli:-}" != "true" ]]; then
        override_tensor="${override_tensor:-per_layer_token_embd.weight=CPU}";
      fi
      reasoning="${reasoning:-on}";
      speculative="${speculative:-false}";
      spec_type="${spec_type:-draft-mtp}";
      draft_max="${draft_max:-2}";
      mmproj_required="${mmproj_required:-true}";

      if [[ "${chat_template_kwargs_cli:-}" != "true" && -z "${chat_template_kwargs}" ]]; then
        if [[ "${reasoning}" == "off" ]]; then
          chat_template_kwargs='{"enable_thinking":false}';
        elif [[ -n "${reasoning_effort}" ]]; then
          if [[ "${reasoning_effort}" =~ ^[0-9]+$ ]]; then
            chat_template_kwargs="{\"reasoning_effort\":${reasoning_effort}}";
          else
            chat_template_kwargs="{\"reasoning_effort\":\"${reasoning_effort}\"}";
          fi
        else
          chat_template_kwargs='{"reasoning_effort":75}';
        fi
      fi

      if [[ "${reasoning_effort}" =~ ^[0-9]+$ ]]; then
        reasoning_effort="";
      fi
      ;;
    *)
      echo "Error: unsupported family '${active_family}' for high profile." >&2;
      exit 1;
      ;;
  esac
}
