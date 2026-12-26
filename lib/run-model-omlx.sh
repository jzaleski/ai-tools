#!/usr/bin/env bash

set -e;

repo_root="${repo_root:-"$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"}";
OMLX_VENV_DIR="${OMLX_VENV_DIR:-"$HOME/.local/share/omlx/venv"}";
OMLX_VENV_DIR="${OMLX_VENV_DIR/#\~/$HOME}";

find_omlx() {
  if [[ -x "$HOME/.local/bin/omlx" ]]; then
    echo "$HOME/.local/bin/omlx";
  elif [[ -x "${OMLX_VENV_DIR}/bin/omlx" ]]; then
    echo "${OMLX_VENV_DIR}/bin/omlx";
  elif [[ -x "/usr/local/bin/omlx" ]]; then
    echo "/usr/local/bin/omlx";
  elif [[ -x "/opt/homebrew/bin/omlx" ]]; then
    echo "/opt/homebrew/bin/omlx";
  elif command -v omlx >/dev/null 2>&1; then
    command -v omlx;
  else
    echo "omlx";
  fi
}

find_hf() {
  if command -v hf >/dev/null 2>&1; then
    command -v hf;
  elif command -v pyenv >/dev/null 2>&1 && pyenv which hf >/dev/null 2>&1; then
    pyenv which hf;
  elif [[ -x "$HOME/.local/bin/hf" ]]; then
    echo "$HOME/.local/bin/hf";
  elif [[ -x "${OMLX_VENV_DIR}/bin/hf" ]]; then
    echo "${OMLX_VENV_DIR}/bin/hf";
  else
    echo "hf";
  fi
}

omlx_is_loopback_host_list() {
  local raw="${1:-}";
  local item;
  local trimmed;
  local count=0;
  local -a parts=();

  if [[ -z "${raw}" ]]; then
    return 1;
  fi

  IFS=',' read -r -a parts <<< "${raw}";
  for item in "${parts[@]}"; do
    trimmed="${item#"${item%%[![:space:]]*}"}";
    trimmed="${trimmed%"${trimmed##*[![:space:]]}"}";
    trimmed="${trimmed#\[}";
    trimmed="${trimmed%\]}";
    if [[ -z "${trimmed}" ]]; then
      continue;
    fi
    count=$((count + 1));
    case "${trimmed}" in
      127.0.0.1|localhost|::1)
        ;;
      *)
        return 1;
        ;;
    esac
  done

  if [[ "${count}" -eq 0 ]]; then
    return 1;
  fi
  return 0;
}

check_omlx_settings_api_key() {
  local py_bin="${1}";
  local settings_path="${2}";

  if ! command -v "${py_bin}" >/dev/null 2>&1 && [[ ! -x "${py_bin}" ]]; then
    echo "false";
    return 0;
  fi

  "${py_bin}" - "${settings_path}" <<'PYEOF'
import json
import sys

settings_path = sys.argv[1]
try:
    with open(settings_path, "r", encoding="utf-8") as f:
        data = json.load(f)
except Exception:
    print("false")
    sys.exit(0)

if not isinstance(data, dict):
    print("false")
    sys.exit(0)

auth = data.get("auth")
if isinstance(auth, dict):
    api_key = auth.get("api_key")
    if isinstance(api_key, str) and len(api_key) > 0:
        print("true")
        sys.exit(0)

print("false")
PYEOF
}

update_omlx_auth_settings() {
  local py_bin="${1}";
  local settings_path="${2}";
  local bind_mode="${3:-network}";

  if ! command -v "${py_bin}" >/dev/null 2>&1 && [[ ! -x "${py_bin}" ]]; then
    echo "Error: Python 3 not found. Please run bin/configure-python." >&2;
    exit 1;
  fi

  "${py_bin}" - "${settings_path}" "${bind_mode}" <<'PYEOF'
import copy
import datetime
import json
import os
import shutil
import sys
import tempfile

settings_path = sys.argv[1]
bind_mode = sys.argv[2]
existing_data = None
file_existed = os.path.exists(settings_path)
if file_existed:
    try:
        with open(settings_path, "r", encoding="utf-8") as f:
            existing_data = json.load(f)
    except Exception as exc:
        print(
            f"Error: failed to parse existing oMLX settings '{settings_path}': {exc}",
            file=sys.stderr,
        )
        sys.exit(1)
    if not isinstance(existing_data, dict):
        print(
            f"Error: existing oMLX settings '{settings_path}' must be a JSON object.",
            file=sys.stderr,
        )
        sys.exit(1)
    data = copy.deepcopy(existing_data)
else:
    data = {}

auth = data.get("auth")
if auth is None:
    auth = {}
    data["auth"] = auth
elif not isinstance(auth, dict):
    print(
        f"Error: 'auth' in '{settings_path}' must be a JSON object.",
        file=sys.stderr,
    )
    sys.exit(1)

api_key_val = auth.get("api_key")
has_api_key = "true" if (isinstance(api_key_val, str) and len(api_key_val) > 0) else "false"

if bind_mode == "loopback":
    if has_api_key == "false":
        auth["skip_api_key_verification"] = True
else:
    auth["skip_api_key_verification"] = False
    auth["allow_unauthenticated_inference"] = True

if file_existed and existing_data == data:
    print(has_api_key)
    sys.exit(0)

if file_existed:
    timestamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    backup_path = f"{settings_path}.bak.{timestamp}"
    shutil.copy2(settings_path, backup_path)

settings_dir = os.path.dirname(settings_path)
os.makedirs(settings_dir, exist_ok=True)
fd, tmp_path = tempfile.mkstemp(prefix=".settings.", suffix=".tmp", dir=settings_dir)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    os.replace(tmp_path, settings_path)
except Exception:
    if os.path.exists(tmp_path):
        os.unlink(tmp_path)
    raise

print(has_api_key)
PYEOF
}

update_omlx_model_settings() {
  local py_bin="${1}";
  local settings_path="${2}";
  local model_id="${3}";
  local local_model_dir="${4}";
  local model_alias="${5}";
  local max_ctx="${6}";
  local temp_val="${7}";
  local top_p_val="${8}";
  local top_k_val="${9}";
  local min_p_val="${10}";
  local presence_penalty_val="${11}";
  local repeat_penalty_val="${12}";
  local speculative_val="${13}";
  local reasoning_val="${14}";
  local thinking_budget_val="${15}";
  local chat_template_kwargs_val="${16}";

  if ! command -v "${py_bin}" >/dev/null 2>&1 && [[ ! -x "${py_bin}" ]]; then
    echo "Error: Python 3 not found. Please run bin/configure-python." >&2;
    exit 1;
  fi

  "${py_bin}" - \
    "${settings_path}" \
    "${model_id}" \
    "${local_model_dir}" \
    "${model_alias}" \
    "${max_ctx}" \
    "${temp_val}" \
    "${top_p_val}" \
    "${top_k_val}" \
    "${min_p_val}" \
    "${presence_penalty_val}" \
    "${repeat_penalty_val}" \
    "${speculative_val}" \
    "${reasoning_val}" \
    "${thinking_budget_val}" \
    "${chat_template_kwargs_val}" <<'PYEOF'
import copy
import datetime
import json
import os
import shutil
import sys
import tempfile

(
    settings_path,
    model_id,
    local_model_dir,
    model_alias,
    max_ctx_str,
    temp_str,
    top_p_str,
    top_k_str,
    min_p_str,
    presence_penalty_str,
    repeat_penalty_str,
    speculative_val,
    reasoning_val,
    thinking_budget_str,
    chat_template_kwargs_str,
) = sys.argv[1:]

existing_data = None
file_existed = os.path.exists(settings_path)
if file_existed:
    try:
        with open(settings_path, "r", encoding="utf-8") as f:
            existing_data = json.load(f)
    except Exception as exc:
        print(
            f"Error: failed to parse existing oMLX settings '{settings_path}': {exc}",
            file=sys.stderr,
        )
        sys.exit(1)
    if not isinstance(existing_data, dict):
        print(
            f"Error: existing oMLX settings '{settings_path}' must be a JSON object.",
            file=sys.stderr,
        )
        sys.exit(1)
    data = copy.deepcopy(existing_data)
else:
    data = {}

if data.get("version") is None:
    data["version"] = 4

models = data.get("models")
if models is None:
    models = {}
    data["models"] = models
elif not isinstance(models, dict):
    print(
        f"Error: 'models' in '{settings_path}' must be a JSON object.",
        file=sys.stderr,
    )
    sys.exit(1)

existing_entry = models.get(model_id)
if existing_entry is None:
    entry = {}
elif isinstance(existing_entry, dict):
    entry = copy.deepcopy(existing_entry)
else:
    print(
        f"Error: model entry '{model_id}' in '{settings_path}' must be a JSON object.",
        file=sys.stderr,
    )
    sys.exit(1)

mtp_enabled = False
if speculative_val != "false":
    index_path = os.path.join(local_model_dir, "model.safetensors.index.json")
    if os.path.isfile(index_path):
        try:
            with open(index_path, "r", encoding="utf-8") as f:
                index_data = json.load(f)
            weight_map = index_data.get("weight_map") if isinstance(index_data, dict) else None
            if isinstance(weight_map, dict):
                mtp_enabled = any(
                    key.startswith("mtp.") or ".mtp." in key
                    for key in weight_map.keys()
                )
        except Exception as exc:
            print(
                f"Warning: could not parse '{index_path}' for MTP detection: {exc}",
                file=sys.stderr,
            )

trust_remote_code = False
tok_cfg_path = os.path.join(local_model_dir, "tokenizer_config.json")
if os.path.isfile(tok_cfg_path):
    try:
        with open(tok_cfg_path, "r", encoding="utf-8") as f:
            tok_cfg = json.load(f)
        if isinstance(tok_cfg, dict) and tok_cfg.get("auto_map") is not None:
            trust_remote_code = True
    except Exception as exc:
        print(
            f"Warning: could not parse '{tok_cfg_path}' for auto_map detection: {exc}",
            file=sys.stderr,
        )

thinking_budget_int = int(thinking_budget_str)
thinking_budget_enabled = (thinking_budget_int > 0) and (reasoning_val != "off")

entry["model_alias"] = model_alias
entry["max_context_window"] = int(max_ctx_str)
entry["temperature"] = float(temp_str)
entry["top_p"] = float(top_p_str)
entry["top_k"] = int(top_k_str)
entry["min_p"] = float(min_p_str)
entry["presence_penalty"] = float(presence_penalty_str)
entry["repetition_penalty"] = float(repeat_penalty_str)
entry["mtp_enabled"] = mtp_enabled

if trust_remote_code:
    entry["trust_remote_code"] = True
else:
    entry.pop("trust_remote_code", None)

entry["thinking_budget_enabled"] = thinking_budget_enabled
entry["thinking_budget_tokens"] = thinking_budget_int if thinking_budget_enabled else None
entry["enable_thinking"] = False if reasoning_val == "off" else None

if chat_template_kwargs_str:
    try:
        parsed_kwargs = json.loads(chat_template_kwargs_str)
    except Exception as exc:
        print(
            f"Error: invalid JSON for --chat-template-kwargs: {exc}",
            file=sys.stderr,
        )
        sys.exit(1)
    if not isinstance(parsed_kwargs, dict):
        print(
            "Error: --chat-template-kwargs must be a JSON object.",
            file=sys.stderr,
        )
        sys.exit(1)
    entry["chat_template_kwargs"] = parsed_kwargs
else:
    entry.pop("chat_template_kwargs", None)

models[model_id] = entry

if file_existed and existing_data == data:
    sys.exit(0)

if file_existed:
    timestamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    backup_path = f"{settings_path}.bak.{timestamp}"
    shutil.copy2(settings_path, backup_path)

settings_dir = os.path.dirname(settings_path)
os.makedirs(settings_dir, exist_ok=True)
fd, tmp_path = tempfile.mkstemp(prefix=".model_settings.", suffix=".tmp", dir=settings_dir)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    os.replace(tmp_path, settings_path)
except Exception:
    if os.path.exists(tmp_path):
        os.unlink(tmp_path)
    raise
PYEOF
}

run_omlx_backend() {
  local omlx_os="${OMLX_UNAME_S:-"$(uname -s 2>/dev/null || echo "unknown")"}";
  local omlx_arch="${OMLX_UNAME_M:-"$(uname -m 2>/dev/null || echo "unknown")"}";

  if [[ "${omlx_os}" != "Darwin" ]]; then
    echo "Error: --omlx is only supported on macOS Apple Silicon (detected OS '${omlx_os}')." >&2;
    exit 1;
  fi

  if [[ "${omlx_arch}" != "arm64" ]]; then
    echo "Error: --omlx requires Apple Silicon (arm64; detected '${omlx_arch}')." >&2;
    exit 1;
  fi

  local default_omlx_model="";
  local default_thinking_budget="";
  local default_hot_cache_max_size="";

  profile_resolve_omlx;
  profile_apply_omlx_defaults;

  OMLX_BIN="${OMLX_BIN:-"$(find_omlx)"}";
  HF_BIN="${HF_BIN:-"$(find_hf)"}";

  local omlx_home="${OMLX_HOME:-"$HOME/.omlx"}";
  omlx_home="${omlx_home/#\~/$HOME}";
  local omlx_model_dir="${OMLX_MODEL_DIR:-"${omlx_home}/run-model-dir"}";
  omlx_model_dir="${omlx_model_dir/#\~/$HOME}";
  local omlx_cache_dir="${paged_ssd_cache_dir:-"${omlx_home}/cache"}";
  omlx_cache_dir="${omlx_cache_dir/#\~/$HOME}";

  local omlx_model="${model}";
  if [[ -z "${omlx_model}" ]]; then
    omlx_model="${default_omlx_model}";
  fi

  local is_local_model="false";
  if [[ "${omlx_model}" == /* || "${omlx_model}" == ./* || "${omlx_model}" == ../* || "${omlx_model}" == "~"* || -d "${omlx_model}" ]]; then
    is_local_model="true";
  fi

  local local_model_dir;
  if [[ "${is_local_model}" == "true" ]]; then
    local_model_dir="${omlx_model/#\~/$HOME}";
    if [[ "${download_only}" == "true" ]]; then
      echo "Error: --download-only cannot be used with a local model directory ('${local_model_dir}')." >&2;
      exit 1;
    fi
    if [[ "${dry_run}" != "true" && ! -d "${local_model_dir}" ]]; then
      echo "Error: local model directory not found: ${local_model_dir}" >&2;
      exit 1;
    fi
    if [[ -d "${local_model_dir}" ]]; then
      local_model_dir="$(cd "${local_model_dir}" && pwd -P)";
    fi
  else
    local hf_repo_re='^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$';
    if [[ ! "${omlx_model}" =~ ${hf_repo_re} ]]; then
      echo "Error: invalid Hugging Face repo ID '${omlx_model}'. Expected '<namespace>/<repo>'." >&2;
      exit 1;
    fi
    local hf_namespace="${omlx_model%%/*}";
    local hf_repo_name="${omlx_model#*/}";
    if [[ "${hf_namespace}" == "." || "${hf_namespace}" == ".." || "${hf_repo_name}" == "." || "${hf_repo_name}" == ".." ]]; then
      echo "Error: invalid Hugging Face repo ID '${omlx_model}' ('.' and '..' segments are not allowed)." >&2;
      exit 1;
    fi
    local_model_dir="${MODELS_DIR}/${omlx_model}";
  fi

  if [[ "${local_model_dir}" != "/" ]]; then
    local_model_dir="${local_model_dir%/}";
  fi

  local omlx_model_id;
  omlx_model_id="$(basename "${local_model_dir}")";

  if [[ "${dry_run}" != "true" && "${download_only}" != "true" ]]; then
    if ! command -v "${OMLX_BIN}" >/dev/null 2>&1 && [[ ! -x "${OMLX_BIN}" ]]; then
      echo "Error: omlx not found. Please run: EXTENDED_BOOTSTRAP=true bin/configure-omlx" >&2;
      exit 1;
    fi
  fi

  if [[ "${is_local_model}" != "true" ]]; then
    local sentinel="${local_model_dir}/.download-complete";
    local need_model_download="false";

    if [[ "${download_only}" == "true" || ! -f "${sentinel}" ]]; then
      need_model_download="true";
    fi

    if [[ "${dry_run}" != "true" && "${need_model_download}" == "true" ]]; then
      if ! command -v "${HF_BIN}" >/dev/null 2>&1 && [[ ! -x "${HF_BIN}" ]]; then
        echo "Error: Hugging Face CLI ('hf') not found." >&2;
        echo "Please run bin/configure-python or install dependencies with: pip install -r requirements.txt" >&2;
        exit 1;
      fi
      echo "Downloading ${omlx_model} -> ${local_model_dir} ...";
      "${HF_BIN}" download "${omlx_model}" --local-dir "${local_model_dir}" || {
        echo "Error: Hugging Face model download failed for '${omlx_model}'." >&2;
        exit 1;
      };
      touch "${sentinel}";
    fi

    if [[ "${download_only}" == "true" ]]; then
      if [[ "${dry_run}" == "true" ]]; then
        echo "${HF_BIN}" download "${omlx_model}" --local-dir "${local_model_dir}";
      fi
      exit 0;
    fi
  fi

  local py_bin="";
  if [[ "${dry_run}" != "true" ]]; then
    if [[ -d "${local_model_dir}" ]]; then
      local_model_dir="$(cd "${local_model_dir}" && pwd -P)";
    fi

    mkdir -p "${omlx_home}" "${omlx_model_dir}";

    local entry;
    for entry in "${omlx_model_dir}"/* "${omlx_model_dir}"/.*; do
      if [[ -L "${entry}" ]]; then
        rm -f "${entry}";
      fi
    done

    if [[ -e "${omlx_model_dir}/${omlx_model_id}" && ! -L "${omlx_model_dir}/${omlx_model_id}" ]]; then
      echo "Error: non-symlink path already exists at '${omlx_model_dir}/${omlx_model_id}'." >&2;
      exit 1;
    fi

    ln -s "${local_model_dir}" "${omlx_model_dir}/${omlx_model_id}";

    py_bin="$(find_python)";
    local omlx_ctx_size="${ctx_size:-${PROFILE_DEFAULT_CTX_SIZE:-65536}}";
    update_omlx_model_settings \
      "${py_bin}" \
      "${omlx_home}/model_settings.json" \
      "${omlx_model_id}" \
      "${local_model_dir}" \
      "${PROFILE_ALIAS}" \
      "${omlx_ctx_size}" \
      "${temp}" \
      "${top_p}" \
      "${top_k}" \
      "${min_p}" \
      "${presence_penalty}" \
      "${repeat_penalty}" \
      "${speculative:-true}" \
      "${reasoning}" \
      "${thinking_budget}" \
      "${chat_template_kwargs}";
  fi

  local cmd_args=(
    serve
    --base-path "${omlx_home}"
    --model-dir "${omlx_model_dir}"
    --host "${host}"
    --port "${port}"
  );

  if [[ "${omlx_no_cache}" == "true" ]]; then
    cmd_args+=(--no-cache);
  else
    cmd_args+=(
      --paged-ssd-cache-dir "${omlx_cache_dir}"
      --hot-cache-max-size "${hot_cache_max_size}"
    );
  fi

  local effective_host="${host}";
  local extra_has_api_key="false";
  local extra_has_headless="false";
  if [[ ${#extra_args[@]} -gt 0 ]]; then
    local i=0;
    local extra_count=${#extra_args[@]};
    while [[ ${i} -lt ${extra_count} ]]; do
      local arg="${extra_args[${i}]}";
      case "${arg}" in
        --host|-H)
          if [[ $((i + 1)) -lt ${extra_count} ]]; then
            effective_host="${extra_args[$((i + 1))]}";
            i=$((i + 2));
            continue;
          fi
          ;;
        --host=*|-H=*)
          effective_host="${arg#*=}";
          ;;
        --api-key)
          if [[ $((i + 1)) -lt ${extra_count} && -n "${extra_args[$((i + 1))]}" ]]; then
            extra_has_api_key="true";
            i=$((i + 2));
            continue;
          fi
          ;;
        --api-key=*)
          if [[ -n "${arg#*=}" ]]; then
            extra_has_api_key="true";
          fi
          ;;
        --headless)
          extra_has_headless="true";
          ;;
      esac
      i=$((i + 1));
    done
  fi

  if [[ "${omlx_admin:-false}" != "true" && "${extra_has_headless}" != "true" ]]; then
    cmd_args+=(--headless);
  fi

  if ! omlx_is_loopback_host_list "${effective_host}"; then
    local has_supplied_api_key="false";
    if [[ -n "${OMLX_API_KEY:-}" || "${extra_has_api_key}" == "true" ]]; then
      has_supplied_api_key="true";
    fi

    if [[ "${dry_run}" != "true" ]]; then
      local settings_has_api_key;
      settings_has_api_key="$(update_omlx_auth_settings "${py_bin}" "${omlx_home}/settings.json" "network")";
      if [[ "${settings_has_api_key}" == "true" ]]; then
        has_supplied_api_key="true";
      fi
    elif [[ -f "${omlx_home}/settings.json" ]]; then
      py_bin="$(find_python)";
      local settings_has_api_key;
      settings_has_api_key="$(check_omlx_settings_api_key "${py_bin}" "${omlx_home}/settings.json")";
      if [[ "${settings_has_api_key}" == "true" ]]; then
        has_supplied_api_key="true";
      fi
    fi

    if [[ "${has_supplied_api_key}" != "true" ]]; then
      if [[ "${dry_run}" == "true" ]]; then
        cmd_args+=(--api-key "[EPHEMERAL]");
      else
        local ephemeral_key;
        ephemeral_key="$("${py_bin}" -c 'import secrets; print(secrets.token_hex(32))')";
        cmd_args+=(--api-key "${ephemeral_key}");
      fi
    fi
  elif [[ "${dry_run}" != "true" && -z "${OMLX_API_KEY:-}" && "${extra_has_api_key}" != "true" ]]; then
    update_omlx_auth_settings "${py_bin}" "${omlx_home}/settings.json" "loopback" >/dev/null;
  fi

  if [[ "${dry_run}" == "true" ]]; then
    echo "${OMLX_BIN}" "${cmd_args[@]}" "${extra_args[@]}";
    exit 0;
  fi

  exec "${OMLX_BIN}" "${cmd_args[@]}" "${extra_args[@]}";
}