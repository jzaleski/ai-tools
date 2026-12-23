#!/usr/bin/env bash

set -e;

PROFILE_NAME="text";
PROFILE_ALIAS="jzaleski/text";
PROFILE_BACKENDS="llama.cpp";
PROFILE_DEFAULT_PORT="8080";
PROFILE_DEFAULT_CTX_SIZE="65536";
PROFILE_CAPABILITIES="text,tools";

profile_resolve_gguf() {
  local quant="${1}";
  hf_repo="unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF";
  num_parts="1";
  mmproj_hf_filename="";
  mtp_hf_filename="";

  local hf_filename="";
  case "${quant}" in
    2|3|4|5|6|8)
      hf_filename="Mistral-Small-3.2-24B-Instruct-2506-UD-Q${quant}_K_XL.gguf";
      ;;
    *)
      echo "Error: unsupported quantization '${quant}' for text profile." >&2;
      exit 1;
      ;;
  esac

  hf_base="${hf_filename}";
  local subdir="UD-Q${quant}_K_XL";
  if [[ -f "${MODELS_DIR}/${hf_repo}/${subdir}/${hf_filename}" ]]; then
    model="${MODELS_DIR}/${hf_repo}/${subdir}/${hf_filename}";
  elif [[ -f "${MODELS_DIR}/${hf_repo}/${hf_filename}" ]]; then
    model="${MODELS_DIR}/${hf_repo}/${hf_filename}";
  elif [[ -f "${MODELS_DIR}/unsloth/${hf_filename}" ]]; then
    model="${MODELS_DIR}/unsloth/${hf_filename}";
  else
    model="${MODELS_DIR}/${hf_repo}/${subdir}/${hf_filename}";
  fi
  base_model="${model}";
}

profile_apply_llama_defaults() {
  port="${port:-${PROFILE_DEFAULT_PORT}}";
  temp="${temp:-0.15}";
  top_k="${top_k:--1}";
  top_p="${top_p:-1.00}";
  min_p="${min_p:-0.0}";
  repeat_penalty="${repeat_penalty:-1.0}";
  batch_size="${batch_size:-2048}";
  ubatch_size="${ubatch_size:-1024}";
  cache_type_k="${cache_type_k:-q8_0}";
  cache_type_v="${cache_type_v:-q8_0}";
  cache_ram="${cache_ram:-8192}";
  fit_mode="${fit_mode:-off}";
  draft_max="${draft_max:-5}";
  mmproj_required="${mmproj_required:-false}";
}
