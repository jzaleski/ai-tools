#!/usr/bin/env bash

set -e;

repo_root="${repo_root:-"$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"}";

LLAMA_SERVER="${LLAMA_SERVER:-"$(find_binary llama-server)"}";
LLAMA_CLI="${LLAMA_CLI:-"$(find_binary llama-cli)"}";

run_llama_dot_cpp_backend() {
  if [[ "${purpose}" == "text" ]]; then
    port="${port:-${PORT:-8080}}";
    local alias_name="jzaleski/text";
    temp="${temp:-0.15}";
    top_k="${top_k:--1}";
    top_p="${top_p:-1.00}";
    min_p="${min_p:-0.0}";
    draft_max="${draft_max:-5}";
    local actual_ubatch="${ubatch_size:-1024}";

    local hf_repo="unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF";
    local hf_filename="";
    if [[ -z "${model}" ]]; then
      case "${quantization}" in
        2)
          hf_filename="Mistral-Small-3.2-24B-Instruct-2506-UD-Q2_K_XL.gguf";
          ;;
        3)
          hf_filename="Mistral-Small-3.2-24B-Instruct-2506-UD-Q3_K_XL.gguf";
          ;;
        4)
          hf_filename="Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.gguf";
          ;;
        5)
          hf_filename="Mistral-Small-3.2-24B-Instruct-2506-UD-Q5_K_XL.gguf";
          ;;
        6)
          hf_filename="Mistral-Small-3.2-24B-Instruct-2506-UD-Q6_K_XL.gguf";
          ;;
        8)
          hf_filename="Mistral-Small-3.2-24B-Instruct-2506-UD-Q8_K_XL.gguf";
          ;;
      esac

      local subdir="UD-Q${quantization}_K_XL";
      if [[ -f "${MODELS_DIR}/${hf_repo}/${subdir}/${hf_filename}" ]]; then
        model="${MODELS_DIR}/${hf_repo}/${subdir}/${hf_filename}";
      elif [[ -f "${MODELS_DIR}/${hf_repo}/${hf_filename}" ]]; then
        model="${MODELS_DIR}/${hf_repo}/${hf_filename}";
      elif [[ -f "${MODELS_DIR}/unsloth/${hf_filename}" ]]; then
        model="${MODELS_DIR}/unsloth/${hf_filename}";
      else
        model="${MODELS_DIR}/${hf_repo}/${subdir}/${hf_filename}";
      fi
    fi

    if [[ "${dry_run}" != "true" && -n "${hf_repo:-}" ]]; then
      require_model "${model}" "${hf_repo}" "${hf_filename}";
    fi

    local expanded_model="${model/#\~/$HOME}";

    local mmproj="";
    if [[ -f "${expanded_model%.gguf}.mmproj" ]]; then
      mmproj="${expanded_model%.gguf}.mmproj";
    fi

    if [[ "${speculative}" != "false" && -z "${draft_model}" ]]; then
      if [[ -f "${expanded_model%.gguf}.draft.gguf" ]]; then
        draft_model="${expanded_model%.gguf}.draft.gguf";
      elif [[ -f "${expanded_model%.gguf}.draft" ]]; then
        draft_model="${expanded_model%.gguf}.draft";
      elif [[ -f "${expanded_model%.gguf}.mtp" ]]; then
        draft_model="${expanded_model%.gguf}.mtp";
      elif [[ -f "${expanded_model%.gguf}.mtp.gguf" ]]; then
        draft_model="${expanded_model%.gguf}.mtp.gguf";
      fi
    fi

    local cmd_args=(
      --model "${model}"
    );

    if [[ -n "${mmproj}" ]]; then
      cmd_args+=(--mmproj "${mmproj}");
    fi

    if [[ "${cli_mode}" != "true" ]]; then
      cmd_args+=(
        --alias "${alias_name}"
        --host "${host}"
        --port "${port}"
      );
    fi

    cmd_args+=(
      --flash-attn "${flash_attn}"
      --n-gpu-layers "${n_gpu_layers}"
      --threads "${threads}"
      --batch-size 2048
      --ubatch-size "${actual_ubatch}"
      --ctx-size "${ctx_size}"
      --parallel 1
      --cache-type-k q8_0
      --cache-type-v q8_0
      --load-mode mmap
      --cache-ram 8192
      --fit off
    );

    if [[ "${jinja}" == "true" ]]; then
      cmd_args+=(--jinja);
    fi

    cmd_args+=(
      --temp "${temp}"
      --top-k "${top_k}"
      --top-p "${top_p}"
      --min-p "${min_p}"
      --repeat-penalty 1.0
    );

    if [[ "${speculative}" != "false" ]]; then
      if [[ -n "${draft_model}" ]]; then
        cmd_args+=(
          --spec-type "${spec_type:-draft-simple}"
          --spec-draft-model "${draft_model}"
          --spec-draft-ngl -1
          --spec-draft-n-max "${draft_max}"
        );
      elif [[ -n "${spec_type}" && "${spec_type}" != "ngram-mod" ]]; then
        cmd_args+=(--spec-type "${spec_type}");
      else
        cmd_args+=(
          --spec-type ngram-mod
          --spec-ngram-mod-n-match 16
          --spec-ngram-mod-n-min 4
          --spec-ngram-mod-n-max 16
        );
      fi
    fi

    if [[ "${cli_mode}" != "true" ]]; then
      if [[ "${metrics}" == "true" ]]; then
        cmd_args+=(--metrics);
      fi

      if [[ "${slots}" == "true" ]]; then
        cmd_args+=(--slots);
      fi
    fi

    if [[ -n "${verbosity}" ]]; then
      cmd_args+=(--verbosity "${verbosity}");
    fi

    local target_bin="${LLAMA_SERVER}";
    local target_name="llama-server";
    if [[ "${cli_mode}" == "true" ]]; then
      target_bin="${LLAMA_CLI}";
      target_name="llama-cli";
    fi

    if [[ "${dry_run}" == "true" ]]; then
      echo "${target_bin}" "${cmd_args[@]}" "${extra_args[@]}";
      exit 0;
    fi

    if ! command -v "${target_bin}" >/dev/null 2>&1 && [[ ! -x "${target_bin}" ]]; then
      echo "Error: ${target_name} not found. Please run bin/bootstrap or brew install llama.cpp." >&2;
      exit 1;
    fi

    exec "${target_bin}" "${cmd_args[@]}" "${extra_args[@]}";
  fi

  if [[ "${purpose}" == "multi" ]]; then
    port="${port:-${PORT:-8080}}";
    local alias_name="jzaleski/multi";
    temp="${temp:-1.0}";
    top_k="${top_k:-20}";
    top_p="${top_p:-0.95}";
    min_p="${min_p:-0.0}";
    spec_type="${spec_type:-draft-mtp}";
    draft_max="${draft_max:-2}";
    chat_template_kwargs="${chat_template_kwargs:-"{\"reasoning_effort\":\"high\"}"}";
    local actual_ubatch="${ubatch_size:-512}";

    local hf_repo="unsloth/Qwen4-35B-A3B-GGUF";
    local num_parts=2;
    local base_model="";
    local hf_base="";
    if [[ -z "${model}" ]]; then
      case "${quantization}" in
        2)
          base_model="${MODELS_DIR}/${hf_repo}/UD-Q2_K_XL/Qwen4-35B-A3B-UD-Q2_K_XL.gguf";
          hf_base="UD-Q2_K_XL/Qwen4-35B-A3B-UD-Q2_K_XL.gguf";
          ;;
        3)
          base_model="${MODELS_DIR}/${hf_repo}/UD-Q3_K_XL/Qwen4-35B-A3B-UD-Q3_K_XL.gguf";
          hf_base="UD-Q3_K_XL/Qwen4-35B-A3B-UD-Q3_K_XL.gguf";
          ;;
        4)
          base_model="${MODELS_DIR}/${hf_repo}/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL.gguf";
          hf_base="UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL.gguf";
          ;;
        5)
          base_model="${MODELS_DIR}/${hf_repo}/UD-Q5_K_XL/Qwen4-35B-A3B-UD-Q5_K_XL.gguf";
          hf_base="UD-Q5_K_XL/Qwen4-35B-A3B-UD-Q5_K_XL.gguf";
          ;;
        6)
          base_model="${MODELS_DIR}/${hf_repo}/UD-Q6_K_XL/Qwen4-35B-A3B-UD-Q6_K_XL.gguf";
          hf_base="UD-Q6_K_XL/Qwen4-35B-A3B-UD-Q6_K_XL.gguf";
          ;;
        8)
          base_model="${MODELS_DIR}/${hf_repo}/UD-Q8_K_XL/Qwen4-35B-A3B-UD-Q8_K_XL.gguf";
          hf_base="UD-Q8_K_XL/Qwen4-35B-A3B-UD-Q8_K_XL.gguf";
          ;;
      esac
      model="${base_model%.gguf}-00001-of-$(printf "%05d" "${num_parts}").gguf";
    fi

    local expanded_model="${model/#\~/$HOME}";
    local expanded_base="${base_model:+"${base_model/#\~/$HOME}"}";

    local mmproj="";
    local draft_file="";
    if [[ -n "${expanded_base:-}" ]]; then
      mmproj="${expanded_base%.gguf}.mmproj";
      draft_file="${expanded_base%.gguf}.mtp";
    else
      mmproj="${expanded_model%.gguf}.mmproj";
      draft_file="${expanded_model%.gguf}.mtp";
    fi

    if [[ "${dry_run}" != "true" ]]; then
      if [[ -n "${base_model:-}" ]]; then
        require_split_model "${base_model}" "${hf_repo}" "${hf_base}" "${num_parts}";
      fi
      require_model "${mmproj}" "${hf_repo}" "mmproj-BF16.gguf";
      if [[ "${speculative}" != "false" && -n "${draft_model}" && ! -f "${draft_model}" ]]; then
        require_model "${draft_model}" "${hf_repo}" "MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf";
      fi
    fi

    local cmd_args=(
      --model "${model}"
      --mmproj "${mmproj}"
    );

    if [[ "${cli_mode}" != "true" ]]; then
      cmd_args+=(
        --alias "${alias_name}"
        --host "${host}"
        --port "${port}"
      );
    fi

    cmd_args+=(
      --n-gpu-layers "${n_gpu_layers}"
      --ctx-size "${ctx_size}"
      --parallel 1
      --batch-size 2048
      --ubatch-size "${actual_ubatch}"
      --flash-attn "${flash_attn}"
      --cache-type-k f16
      --cache-type-v f16
      --load-mode mmap
      --lazy-mode off
    );

    if [[ "${speculative}" != "false" ]]; then
      cmd_args+=(
        --spec-type "${spec_type}"
        --spec-draft-n-max "${draft_max}"
      );
      if [[ -n "${draft_model}" && "${draft_model_cli}" == "true" ]]; then
        cmd_args+=(
          --spec-draft-model "${draft_model}"
          --spec-draft-ngl -1
        );
      fi
    fi

    cmd_args+=(
      --reasoning "${reasoning}"
      --reasoning-effort "${reasoning_effort}"
      --temp "${temp}"
      --top-p "${top_p}"
      --top-k "${top_k}"
      --min-p "${min_p}"
      --presence-penalty 0.0
      --repeat-penalty 1.0
    );

    if [[ "${jinja}" == "true" ]]; then
      cmd_args+=(--jinja);
    fi

    if [[ -n "${chat_template_kwargs}" ]]; then
      cmd_args+=(--chat-template-kwargs "${chat_template_kwargs}");
    fi

    if [[ "${cli_mode}" != "true" ]]; then
      if [[ "${metrics}" == "true" ]]; then
        cmd_args+=(--metrics);
      fi

      if [[ "${slots}" == "true" ]]; then
        cmd_args+=(--slots);
      fi
    fi

    if [[ -n "${verbosity}" ]]; then
      cmd_args+=(--verbosity "${verbosity}");
    fi

    local target_bin="${LLAMA_SERVER}";
    local target_name="llama-server";
    if [[ "${cli_mode}" == "true" ]]; then
      target_bin="${LLAMA_CLI}";
      target_name="llama-cli";
    fi

    if [[ "${dry_run}" == "true" ]]; then
      echo "${target_bin}" "${cmd_args[@]}" "${extra_args[@]}";
      exit 0;
    fi

    if ! command -v "${target_bin}" >/dev/null 2>&1 && [[ ! -x "${target_bin}" ]]; then
      echo "Error: ${target_name} not found. Please run bin/bootstrap or brew install llama.cpp." >&2;
      exit 1;
    fi

    exec "${target_bin}" "${cmd_args[@]}" "${extra_args[@]}";
  fi
}
