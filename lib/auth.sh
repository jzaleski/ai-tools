#!/usr/bin/env bash

set -e;

is_loopback_host_list() {
  local host_str="${1:-}";
  if [[ -z "${host_str}" || "${host_str}" == *, ]]; then
    return 1;
  fi

  local IFS=',';
  local -a entries=();
  read -ra entries <<< "${host_str}";
  if [[ "${#entries[@]}" -eq 0 ]]; then
    return 1;
  fi

  local entry;
  for entry in "${entries[@]}"; do
    entry="${entry#"${entry%%[![:space:]]*}"}";
    entry="${entry%"${entry##*[![:space:]]}"}";
    entry="${entry#\[}";
    entry="${entry%\]}";
    case "${entry}" in
      127.0.0.1|localhost|::1) ;;
      *)
        return 1;
        ;;
    esac
  done
  return 0;
}

resolve_auth_config() {
  local host_val="${1:-}";
  local backend_val="${2:-}";
  local dry_run_val="${3:-false}";

  if [[ "${api_key_cli:-}" == "true" && "${no_auth:-}" == "true" ]]; then
    echo "Error: --api-key cannot be combined with --no-auth." >&2;
    exit 1;
  fi

  if [[ "${no_auth:-}" == "true" ]]; then
    api_key="";
    if [[ "${backend_val}" == "omlx" ]] && ! is_loopback_host_list "${host_val}"; then
      echo "Error: oMLX does not permit unauthenticated non-loopback binds; set JZALESKI_AI_TOOLS_API_KEY or bind to loopback." >&2;
      exit 1;
    fi
    return 0;
  fi

  if [[ "${api_key_cli:-}" == "true" ]]; then
    api_key="${api_key_val:-${api_key_cli_val:-}}";
  else
    api_key="${JZALESKI_AI_TOOLS_API_KEY:-}";
  fi

  if [[ -z "${api_key}" ]]; then
    if ! is_loopback_host_list "${host_val}"; then
      echo "Error: JZALESKI_AI_TOOLS_API_KEY (or --api-key) is required when binding to non-loopback host '${host_val}'. Set a 32-64 character secret in JZALESKI_AI_TOOLS_API_KEY or pass --no-auth to override." >&2;
      exit 1;
    elif [[ "${dry_run_val}" != "true" ]]; then
      echo "Notice: JZALESKI_AI_TOOLS_API_KEY is not set; starting without API-key authentication." >&2;
    fi
  elif [[ "${#api_key}" -lt 32 ]]; then
    echo "Warning: API key is shorter than 32 characters (${#api_key} chars); a 32-64 character secret is recommended." >&2;
  fi
}

print_redacted_cmd() {
  local redact_next="false";
  local first="true";
  local arg;
  for arg in "$@"; do
    if [[ "${first}" == "true" ]]; then
      first="false";
    else
      printf ' ';
    fi
    if [[ "${redact_next}" == "true" ]]; then
      printf '%s' '[REDACTED]';
      redact_next="false";
    elif [[ "${arg}" == "--api-key" ]]; then
      printf '%s' "${arg}";
      redact_next="true";
    elif [[ "${arg}" == --api-key=* ]]; then
      printf '%s' '--api-key=[REDACTED]';
    else
      printf '%s' "${arg}";
    fi
  done
  printf '\n';
}
