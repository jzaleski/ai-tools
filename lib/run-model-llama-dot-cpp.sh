#!/usr/bin/env bash

set -e;

repo_root="${repo_root:-"$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"}";

LLAMA_SERVER="${LLAMA_SERVER:-"$(find_binary llama-server)"}";
LLAMA_CLI="${LLAMA_CLI:-"$(find_binary llama-cli)"}";

# Resolves a comma-separated GPU spec list (indices, case-insensitive name
# substrings, or GPU UUIDs) against nvidia-smi and prints an ordered
# CUDA_VISIBLE_DEVICES UUID list. Only the specified GPUs are included, with the
# first GPU becoming CUDA device 0 (llama.cpp's default main GPU / primary).
# Passing "all" (case-insensitive) leaves CUDA_VISIBLE_DEVICES untouched.
# Exits non-zero on empty list items, duplicate selections, ambiguity, no
# match, missing nvidia-smi, or a pre-set conflicting CUDA_VISIBLE_DEVICES.
resolve_gpus() {
  local raw_specs="${1}";
  local raw_lower;
  raw_lower="$(printf '%s' "${raw_specs}" | tr '[:upper:]' '[:lower:]')";
  if [[ "${raw_lower}" == "all" ]]; then
    return 0;
  fi

  if [[ -n "${CUDA_VISIBLE_DEVICES:-}" ]]; then
    echo "Error: --gpus cannot be combined with a pre-set CUDA_VISIBLE_DEVICES ('${CUDA_VISIBLE_DEVICES}'); unset it to let --gpus select and order the devices." >&2;
    exit 1;
  fi

  local nvidia_smi="${NVIDIA_SMI:-"$(find_binary nvidia-smi)"}";
  if [[ ! -x "${nvidia_smi}" ]]; then
    echo "Error: nvidia-smi not found; --gpus requires nvidia-smi (run bin/bootstrap)." >&2;
    exit 1;
  fi

  local rows;
  if ! rows="$("${nvidia_smi}" --query-gpu=index,name,uuid --format=csv,noheader 2>/dev/null)"; then
    echo "Error: nvidia-smi GPU query failed." >&2;
    exit 1;
  fi

  local all_indices=();
  local all_names=();
  local all_uuids=();
  local line idx name uuid;
  while IFS= read -r line; do
    [[ -z "${line}" ]] && continue;
    if [[ "${line}" =~ ^[[:space:]]*([0-9]+)[[:space:]]*,[[:space:]]*(.*)[[:space:]]*,[[:space:]]*([^,[:space:]]+)[[:space:]]*$ ]]; then
      idx="${BASH_REMATCH[1]}";
      name="${BASH_REMATCH[2]}";
      name="${name%"${name##*[![:space:]]}"}";
      uuid="${BASH_REMATCH[3]}";
      all_indices+=("${idx}");
      all_names+=("${name}");
      all_uuids+=("${uuid}");
    fi
  done <<< "${rows}";

  if [[ "${#all_uuids[@]}" -eq 0 ]]; then
    echo "Error: nvidia-smi reported no GPUs." >&2;
    exit 1;
  fi

  local specs=();
  local remaining="${raw_specs}";
  while true; do
    if [[ "${remaining}" == *,* ]]; then
      specs+=("${remaining%%,*}");
      remaining="${remaining#*,}";
    else
      specs+=("${remaining}");
      break;
    fi
  done

  local selected_uuids=();
  local raw_spec spec spec_lower;
  for raw_spec in "${specs[@]}"; do
    spec="${raw_spec#"${raw_spec%%[![:space:]]*}"}";
    spec="${spec%"${spec##*[![:space:]]}"}";
    if [[ -z "${spec}" ]]; then
      echo "Error: --gpus contains an empty GPU specification in '${raw_specs}'." >&2;
      exit 1;
    fi

    spec_lower="$(printf '%s' "${spec}" | tr '[:upper:]' '[:lower:]')";
    local match_count=0;
    local matched_pos=-1;
    local i is_match;
    for i in "${!all_uuids[@]}"; do
      is_match="false";
      if [[ "${spec}" =~ ^[0-9]+$ ]]; then
        if [[ "${all_indices[$i]}" == "${spec}" ]]; then
          is_match="true";
        fi
      else
        local name_lower uuid_lower;
        name_lower="$(printf '%s' "${all_names[$i]}" | tr '[:upper:]' '[:lower:]')";
        uuid_lower="$(printf '%s' "${all_uuids[$i]}" | tr '[:upper:]' '[:lower:]')";
        if [[ "${name_lower}" == *"${spec_lower}"* || "${uuid_lower}" == *"${spec_lower}"* ]]; then
          is_match="true";
        fi
      fi
      if [[ "${is_match}" == "true" ]]; then
        match_count=$((match_count + 1));
        matched_pos="${i}";
      fi
    done

    if [[ "${match_count}" -eq 0 ]]; then
      echo "Error: --gpus spec '${spec}' does not match any GPU." >&2;
      exit 1;
    fi
    if [[ "${match_count}" -gt 1 ]]; then
      echo "Error: --gpus spec '${spec}' matches multiple GPUs; use an index or full UUID." >&2;
      exit 1;
    fi

    local matched_uuid="${all_uuids[$matched_pos]}";
    if [[ "${#selected_uuids[@]}" -gt 0 ]]; then
      local existing;
      for existing in "${selected_uuids[@]}"; do
        if [[ "${existing}" == "${matched_uuid}" ]]; then
          echo "Error: --gpus '${raw_specs}' selects GPU '${all_names[$matched_pos]}' (${matched_uuid}) more than once." >&2;
          exit 1;
        fi
      done
    fi
    selected_uuids+=("${matched_uuid}");
  done

  local joined="${selected_uuids[0]}";
  local joined_uuid;
  for joined_uuid in "${selected_uuids[@]:1}"; do
    joined="${joined},${joined_uuid}";
  done
  echo "${joined}";
}

run_llama_dot_cpp_backend() {
  local hf_repo="";
  local hf_base="";
  local base_model="";
  local num_parts="1";
  local mmproj_hf_filename="";
  local mtp_hf_filename="";

  profile_apply_llama_defaults;
  threads="${threads:-8}";

  local using_default_gguf="false";
  if [[ -z "${model}" ]]; then
    using_default_gguf="true";
    profile_resolve_gguf "${quantization}";
  elif [[ "${download_only}" == "true" ]]; then
    echo "Error: --download-only cannot be used with a custom local model ('${model}')." >&2;
    exit 1;
  fi

  local expanded_model="${model/#\~/$HOME}";
  local expanded_base="${base_model:+"${base_model/#\~/$HOME}"}";
  if [[ -n "${draft_model}" ]]; then
    draft_model="${draft_model/#\~/$HOME}";
  fi

  local mmproj="";
  if [[ "${mmproj_required}" == "true" && "${using_default_gguf}" == "true" ]]; then
    if [[ -n "${expanded_base:-}" ]]; then
      mmproj="${expanded_base%.gguf}.mmproj";
    else
      mmproj="${expanded_model%.gguf}.mmproj";
    fi
  elif [[ -f "${expanded_model%.gguf}.mmproj" ]]; then
    mmproj="${expanded_model%.gguf}.mmproj";
  fi

  if [[ "${speculative}" != "false" && -z "${draft_model}" && "${spec_type}" != "draft-mtp" ]]; then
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

  if [[ "${download_only}" == "true" && "${dry_run}" == "true" ]]; then
    if [[ "${num_parts}" -eq 1 ]]; then
      echo "${repo_root}/bin/download-model" "${hf_repo}" "${hf_base}" "${model}";
    else
      local local_dir;
      local_dir="$(dirname "${base_model}")";
      local local_base;
      local_base="$(basename "${base_model}" .gguf)";
      local hf_dir;
      hf_dir="$(dirname "${hf_base}")";
      local hf_stem;
      hf_stem="$(basename "${hf_base}" .gguf)";
      if [[ "${hf_dir}" == "." ]]; then
        hf_dir="";
      else
        hf_dir="${hf_dir}/";
      fi
      local i;
      for ((i=1; i<=num_parts; i++)); do
        local part_suffix;
        part_suffix=$(printf -- "-%05d-of-%05d.gguf" "${i}" "${num_parts}");
        echo "${repo_root}/bin/download-model" "${hf_repo}" "${hf_dir}${hf_stem}${part_suffix}" "${local_dir}/${local_base}${part_suffix}";
      done
    fi

    if [[ "${mmproj_required}" == "true" && -n "${mmproj_hf_filename}" ]]; then
      echo "${repo_root}/bin/download-model" "${hf_repo}" "${mmproj_hf_filename}" "${mmproj}";
    fi

    if [[ "${speculative}" != "false" && -n "${draft_model}" && -n "${mtp_hf_filename}" && ! -f "${draft_model}" ]]; then
      echo "${repo_root}/bin/download-model" "${hf_repo}" "${mtp_hf_filename}" "${draft_model}";
    fi
    exit 0;
  fi

  if [[ "${dry_run}" != "true" ]]; then
    if [[ "${using_default_gguf}" == "true" && -n "${hf_repo}" ]]; then
      require_split_model "${base_model}" "${hf_repo}" "${hf_base}" "${num_parts}";
    fi
    if [[ "${mmproj_required}" == "true" && -n "${hf_repo}" && -n "${mmproj_hf_filename}" ]]; then
      require_model "${mmproj}" "${hf_repo}" "${mmproj_hf_filename}";
    fi
    if [[ "${speculative}" != "false" && -n "${draft_model}" && -n "${hf_repo}" && -n "${mtp_hf_filename}" && ! -f "${draft_model}" ]]; then
      require_model "${draft_model}" "${hf_repo}" "${mtp_hf_filename}";
    fi
    if [[ "${download_only}" == "true" ]]; then
      exit 0;
    fi
  fi

  local extra_has_parallel="false";
  local extra_has_fit="false";
  local extra_has_webui="false";
  if [[ ${#extra_args[@]} -gt 0 ]]; then
    local extra_arg;
    for extra_arg in "${extra_args[@]}"; do
      case "${extra_arg}" in
        --parallel|--parallel=*|-np|-np=*)
          extra_has_parallel="true";
          ;;
        --fit|--fit=*|-fit|-fit=*)
          extra_has_fit="true";
          ;;
        --webui|--no-webui|--ui|--no-ui)
          extra_has_webui="true";
          ;;
      esac
    done
  fi

  local cmd_args=(
    --model "${model}"
  );

  if [[ -n "${mmproj}" ]]; then
    cmd_args+=(--mmproj "${mmproj}");
  fi

  if [[ "${cli_mode}" != "true" ]]; then
    cmd_args+=(
      --alias "${PROFILE_ALIAS}"
      --host "${host}"
      --port "${port}"
    );
  fi

  cmd_args+=(
    --flash-attn "${flash_attn}"
    --n-gpu-layers "${n_gpu_layers}"
    --threads "${threads}"
    --batch-size "${batch_size}"
    --ubatch-size "${ubatch_size}"
    --ctx-size "${ctx_size}"
  );

  if [[ "${extra_has_parallel}" != "true" ]]; then
    cmd_args+=(--parallel "${parallel:-1}");
  fi

  cmd_args+=(
    --cache-type-k "${cache_type_k}"
    --cache-type-v "${cache_type_v}"
    --load-mode "${load_mode}"
  );

  if [[ -n "${cache_ram}" ]]; then
    cmd_args+=(--cache-ram "${cache_ram}");
  fi

  if [[ -n "${lazy_mode}" ]]; then
    cmd_args+=(--lazy-mode "${lazy_mode}");
  fi

  if [[ -n "${fit_mode}" && "${extra_has_fit}" != "true" ]]; then
    cmd_args+=(--fit "${fit_mode}");
  fi

  if [[ -n "${override_tensor}" ]]; then
    cmd_args+=(--override-tensor "${override_tensor}");
  fi

  if [[ "${jinja}" == "true" ]]; then
    cmd_args+=(--jinja);
  fi

  if [[ -n "${reasoning}" ]]; then
    cmd_args+=(--reasoning "${reasoning}");
  fi

  if [[ -n "${reasoning_effort}" && "${reasoning}" != "off" ]]; then
    cmd_args+=(--reasoning-effort "${reasoning_effort}");
  fi

  cmd_args+=(
    --temp "${temp}"
    --top-k "${top_k}"
    --top-p "${top_p}"
    --min-p "${min_p}"
  );

  if [[ -n "${presence_penalty}" ]]; then
    cmd_args+=(--presence-penalty "${presence_penalty}");
  fi

  if [[ -n "${repeat_penalty}" ]]; then
    cmd_args+=(--repeat-penalty "${repeat_penalty}");
  fi

  if [[ -n "${chat_template_kwargs}" ]]; then
    cmd_args+=(--chat-template-kwargs "${chat_template_kwargs}");
  fi

  if [[ "${speculative}" != "false" ]]; then
    if [[ "${spec_type}" == "draft-mtp" ]]; then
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
    elif [[ -n "${draft_model}" ]]; then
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

    if [[ "${extra_has_webui}" != "true" ]]; then
      if [[ "${webui:-false}" == "true" ]]; then
        cmd_args+=(--webui);
      else
        cmd_args+=(--no-webui);
      fi
    fi
  fi

  if [[ -n "${verbosity}" ]]; then
    cmd_args+=(--verbosity "${verbosity}");
  fi

  local cuda_devices="";
  if [[ -n "${gpus}" ]]; then
    cuda_devices="$(resolve_gpus "${gpus}")";
    if [[ -n "${cuda_devices}" ]]; then
      export CUDA_VISIBLE_DEVICES="${cuda_devices}";
    fi
  fi

  local target_bin="${LLAMA_SERVER}";
  local target_name="llama-server";
  if [[ "${cli_mode}" == "true" ]]; then
    target_bin="${LLAMA_CLI}";
    target_name="llama-cli";
  fi

  if [[ "${dry_run}" == "true" ]]; then
    if [[ -n "${cuda_devices}" ]]; then
      echo "CUDA_VISIBLE_DEVICES='${cuda_devices}'" "${target_bin}" "${cmd_args[@]}" "${extra_args[@]}";
    else
      echo "${target_bin}" "${cmd_args[@]}" "${extra_args[@]}";
    fi
    exit 0;
  fi

  if ! command -v "${target_bin}" >/dev/null 2>&1 && [[ ! -x "${target_bin}" ]]; then
    echo "Error: ${target_name} not found. Please run: EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp (or brew install llama.cpp)." >&2;
    exit 1;
  fi

  exec "${target_bin}" "${cmd_args[@]}" "${extra_args[@]}";
}
