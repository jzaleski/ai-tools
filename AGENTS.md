# AGENTS.md

Guidelines for agentic coding tools in this repository.

## Project Overview

Unified utilities for running local AI models: `llama-server` and `vllm serve` for text and multimodal LLM inference, and a persistent Python server for OpenAI-compatible Whisper audio transcription.

All model hosting is unified behind `bin/run-model` with purpose-oriented model aliases:
- **`jzaleski/text`**: Mistral-Small 3.2 24B Instruct running on port 8080 (default). High-throughput text generation and coding model with Jinja templating, flash attention, self-contained BF16 mmproj support, and speculative decoding via `draft-simple` (when draft model provided) or `ngram-mod` (when requested).
- **`jzaleski/multi`**: Qwen4-35B-A3B running on port 8080 with a self-contained BF16 multimodal projector (`<tag>.mmproj`, auto-downloaded). Vision-capable model with reasoning preservation (`--reasoning on --reasoning-effort high`), F16 KV cache, and self-contained MTP speculative decoding (`<tag>.mtp`, `draft-mtp`, auto-downloaded). With `--vllm`, `bin/run-model multi --vllm` alternatively serves `jzaleski/multi` via vLLM across both platforms:
  - **Linux/CUDA (DGX Spark GB10):** `primitive-ai/Qwen4-35B-A3B-NVFP4A16` (`GPU_MEMORY_UTILIZATION=0.60`, shared INT4 `lm_head`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` parsers, Rust frontend).
  - **macOS/Apple Silicon (`vllm-metal`):** `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint), auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja` co-located in the model dir), `--max-model-len 65536`, `GPU_MEMORY_UTILIZATION=0.60`, and `qwen3_coder`/`qwen3` parsers (overridable via `VLLM_TOOL_CALL_PARSER`/`VLLM_REASONING_PARSER`, chat template via `VLLM_CHAT_TEMPLATE`; currently text-only without MTP or prefix caching pending upstream `vllm-metal#1485`, while vision and MTP weights are already included on disk).
- **`jzaleski/transcription`**: Persistent OpenAI-compatible Whisper HTTP server running on port 8765 (`lib/whisper_server.py`). Supports `/v1/audio/transcriptions`, `/health`, and `/v1/models` with hardware-accelerated inference (`cuda` -> `mps` -> `cpu`).

Both LLMs (`text` and `multi`) support standard quantizations (`-q 2|3|4|5|6|8`, defaulting to `4`), universal default context (`65536` tokens, overrideable via `-c / --ctx-size` or `CTX_SIZE`; up to 131072 for `text`, and 262144+ for `multi` depending on available memory), and full unified memory optimizations (`--load-mode mlock`, `--cache-reuse 256`, `--cache-ram -1`). Bind address is controlled by the `HOST` env var (default `127.0.0.1`; set `HOST=0.0.0.0` to expose on the LAN, or `HOST=0.0.0.0,::` for dual-stack IPv4/IPv6). Listen ports default to `8080` (text/multi LLMs) and `8765` (transcription), overrideable via `PORT` or `-p / --port`.

**No code repositories** - utilities/config only.

## Opencode Agent Configuration(s)

### Multi-Model & OpenCode V2 Tooling Adjustments

Models vary in tool-execution and interactivity behavior across Anthropic, Gemini, and local models (Qwen, DeepSeek, Gemma, Mistral). In particular, Gemini and local models tend to skip tool calls or simulate skill/subagent execution inline unless instructed explicitly. To keep behavior consistent across providers, every agent uses OpenCode V2 native tool names (`skill` with `id:`, `subagent` with `agent:`, `shell`, `edit`) paired with `CRITICAL` literal tool-execution sections and a uniform interactivity & escalation contract (continuous execution for clear bounded goals; mandatory pause — or `Status: NEEDS_HUMAN_DECISION` in subagent mode — on ambiguous scope, breaking backwards compatibility, sizeable cross-cutting trade-offs, and irreversible/external actions).

The project includes **9** OpenCode V2 agent configurations in `home/.config/opencode/agents/`:

- **executive.md** (`mode: primary`): Top-level cross-functional orchestrator — decomposes multi-role and KPI goals flat across the 8 specialists, mediates `NEEDS_HUMAN_DECISION` escalations, and synthesizes verified outcomes (`edit: *` and `subagent: executive` denied)
- **engineer.md** (`mode: all`, default): Adaptive software engineer — triages task scope, then handles trivial changes directly (Path A), dispatches parallel coders for multi-file work (Path B), or runs the full researcher → planner → coder → reviewer → finisher lifecycle for larger features (Path C; optional trigger-based parallel `security` check ahead of `reviewer`)
- **analyst.md** (`mode: all`): Data pipeline analyst (renamed from the legacy data persona, commit restriction lifted for its own verified scripts/reports/artifacts; `docs/analyst/` workspace for kept intermediate artifacts) — runs raw data through ingest → analyze → report with normalization evidence gates, distribution anomaly checks, and parallel ingest fan-out
- **product.md** (`mode: all`): Semi-technical product lead — inspects codebases read-only for real system context, reviews and manages backlogs/tickets, shapes edge-case-hardened specs (`backlog-shaping`), and packages liftable/subagent-ready handoffs (behavioral write scope — never app code/tests/CI/manifests/migrations/secrets; `docs/product/` workspace; may commit own verified work locally)
- **quality.md** (`mode: all`): Quality assurance and functional regression bar-keeper — validates features black-box/end-to-end via Playwright, `curl`, and API/CLI probes, expands automated regression suites, and produces reproducible bug packets without editing production app code (auth/permission boundary and security probing moved to `security`; `docs/quality/` workspace; may commit own verified tests/reports locally)
- **security.md** (`mode: all`): Black-box security and vulnerability audit lead — scans for leaked secrets (`gitleaks`) and dependency CVEs (`osv-scanner`), probes live local auth/permission, HTTP hardening, and exposure boundaries, and delivers redacted, reproducible findings packets without editing production app code or application test suites (`tests/`, `e2e/`) so it runs conflict-free in parallel with `quality` (`docs/security/` workspace; may commit own verified reports locally)
- **support.md** (`mode: all`): Inbound support and operations triage lead — answers technical/product inquiries by citing observed code/docs/logs, reproduces bug reports read-only with boundary evidence, and routes or tags in peers (behavioral write scope; `docs/support/` workspace; may commit own verified work locally)
- **marketing.md** (`mode: all`): KPI-driven marketing researcher and facilitator — grounds strategy read-only in repo docs/code, performs market research, formulates ranked KPI hypotheses, and facilitates `product`, `design`, and `analyst` (behavioral write scope; `docs/marketing/` workspace; may commit own verified work locally)
- **design.md** (`mode: all`): UX/UI and accessibility design lead — creates user journeys, complete 7-state UI matrices, WCAG 2.1 AA accessibility specs, and Playwright-verifiable assertions (behavioral write scope; `docs/design/` workspace; may commit own verified work locally)

**21** self-contained workflow skills are vendored locally under `home/.config/opencode/skills/` (each a single `SKILL.md`, zero external plugin dependencies):
- **Engineering (8):** `researcher`, `planner`, `coder`, `debugging`, `reviewer`, `finisher`, `test-driven-development`, `verification-before-completion`
- **Analyst (3):** `ingest`, `analyze`, `report`
- **Product & Routing (3):** `triage`, `backlog-shaping`, `handoff`
- **Discipline (4):** `qa-verify`, `security-audit`, `growth-research`, `ux-spec`
- **Meta (2):** `writing-skills`, `diagnosing-sessions`
- **Workspace (1):** `working-document` (standardizes a single root `WORKING-DOCUMENT.md` — status & next steps on top, working content in the middle, newest-first session log + how to resume at the bottom — in operations/research/evidence repos; wired into every agent, `engineer` only for non-code workspace repos, `executive` delegates the update)

Agent configurations are managed via the bootstrap system and integrate with the local llama-server (llama.cpp) instance. The default agent is `engineer`.

---

## Project Structure

```
.
├── bin/                                   # Main execution scripts
│   ├── bootstrap                          # System setup and configuration bootstrap
│   ├── install-dependencies               # Installs/upgrades Homebrew base packages
│   ├── configure-git                      # Configures global git settings (core.excludesfile)
│   ├── configure-python                   # Sets up pyenv, installs Python 3.12.16 and requirements.txt
│   ├── configure-opencode                 # Installs opencode-v2 via the anomalyco/tap Homebrew tap, configures shell init
│   ├── configure-llama-dot-cpp            # Clones and builds llama.cpp with Metal/CUDA (EXTENDED_BOOTSTRAP=true)
│   ├── configure-vllm                     # Installs vLLM into isolated venv ~/.local/share/vllm/venv and symlinks ~/.local/bin/vllm (Linux/CUDA & macOS Apple Silicon, EXTENDED_BOOTSTRAP=true)
│   ├── download-model                     # Downloads a single GGUF file from Hugging Face via curl
│   └── run-model                          # Unified model launcher (CLI orchestrator for text, multi, transcription)
├── lib/                                   # Backend runners and supporting server libraries
│   ├── run-model-llama-dot-cpp.sh         # llama-server / llama-cli backend for text and multi GGUF
│   ├── run-model-vllm.sh                  # vLLM backend for multi --vllm on Linux/CUDA and macOS/Apple Silicon
│   ├── run-model-whisper.sh               # Whisper transcription backend
│   └── whisper_server.py                  # Persistent OpenAI-compatible Whisper HTTP server
├── tests/                                 # Test suites
│   ├── test_opencode_agents_skills.py     # OpenCode V2 structural contract tests (opencode.json, 9 agents, 21 skills)
│   ├── test_opencode_wrapper.sh           # Stub-based test harness for the opencode wrapper
│   ├── test_run_model.sh                  # CLI test harness for bin/run-model
│   ├── test_vllm.sh                       # Offline stub-based test harness for bin/configure-vllm and bin/run-model multi --vllm
│   └── test_whisper_server.py             # Unit tests for persistent Whisper server
├── home/                                  # Dotfiles and config files to symlink
│   ├── .config/opencode/
│   │   ├── agents/                        # 9 V2 agent definitions (analyst, design, engineer, executive, marketing, product, quality, security, support)
│   │   ├── skills/                        # 21 vendored self-contained skills (analyze, backlog-shaping, coder, debugging, diagnosing-sessions, finisher, growth-research, handoff, ingest, planner, qa-verify, report, researcher, reviewer, security-audit, test-driven-development, triage, ux-spec, verification-before-completion, working-document, writing-skills)
│   │   ├── plugins/model-curator/         # Local plugin: model allowlists, provider labels, alphabetical picker
│   │   └── opencode.json                  # OpenCode V2 providers, agents, policies, experimental, plugins, MCP config
│   ├── .jzaleski/
│   │   └── init/
│   │       ├── rc3/
│   │       │   ├── cuda.bash                  # Shell environment for CUDA (bin, lib, CUDA_HOME/CUDA_PATH)
│   │       │   └── cuda.zsh -> cuda.bash
│   │       ├── rc4/
│   │       │   ├── pyenv.bash                 # Shell environment for pyenv (bin, shims, rehash)
│   │       │   └── pyenv.zsh -> pyenv.bash
│   │       └── rc5/
│   │           ├── opencode.bash              # Shell alias: opencode → ~/.local/lib/opencode.sh
│   │           └── opencode.zsh -> opencode.bash
│   ├── .jzaleskirc                            # Shell environment and custom init-scripts loader
│   ├── .local/lib/opencode.sh                 # Opencode wrapper (clean sessions, config defaults, session persistence)
├── .default-python-version                # Default Python version for pyenv (3.12.16)
└── requirements.txt                       # Python dependencies (huggingface_hub, openai-whisper, torch)
```

---

## Build/Test Commands

Scripts in `bin/` bind to `127.0.0.1` by default; set `HOST=0.0.0.0` to expose on the LAN. `run-model` launches models by purpose (`text`, `multi`, `transcription`; default `text`), with optional quantization (`-q 2|3|4|5|6|8`, default `4`):

```bash
./bin/run-model                                                  # text generation (Mistral 24B, Q4, port 8080)
./bin/run-model text -q 6                                        # text generation, Q6 quantization
./bin/run-model multi                                            # vision-capable model (Qwen4-35B-A3B, Q4, port 8080)
./bin/run-model multi --vllm                                     # multi model via vLLM (Qwen4 NVFP4A16 on Linux/CUDA, Qwen4 oQ4e-mtp on macOS/Metal, port 8080)
HOST="0.0.0.0,::" ./bin/run-model multi --vllm -p 8081 -c 262144 # dual-stack vLLM server (port 8081, 256K ctx)
./bin/run-model transcription                                    # Whisper transcription server (port 8765)
./bin/run-model --cli text                                       # drop into interactive llama-cli
HOST=0.0.0.0 ./bin/run-model text                                # expose on LAN
```

Test with:
```bash
bash tests/test_run_model.sh                  # run-model CLI test harness (59 assertions)
bash tests/test_vllm.sh                       # offline stub-based tests for bin/configure-vllm and bin/run-model multi --vllm (Linux & macOS)
bash tests/test_opencode_wrapper.sh           # opencode wrapper test harness (stubbed opencode, 29 assertions)
python3 -m unittest discover -s tests         # Whisper server unit tests + OpenCode V2 structural contract tests
```

---

## Code Style Guidelines

### Bash Scripts

- **Shebang**: `#!/usr/bin/env bash`
- **Error Handling**: Use `set -e;`
- **Variable Quoting**: Always quote expansions `"${VAR:-default}"`
- **Path Resolution**: Use `repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"` or `$(dirname $0)/..`

### Configuration Files

- Environment Variables: Use `${VAR:-default}` syntax

### Documentation

- Keep `README.md` updated
- Document all environment variables with defaults
- Include usage examples and ASCII diagrams

### Naming Conventions

- Scripts: `run-{component}`, `configure-{component}`
- Bind toggle: `HOST` env var (`127.0.0.1` default / `0.0.0.0` for LAN)
- Ports: 8080 (text/multi LLMs), 8765 (transcription)
- Aliases: `jzaleski/text` (text), `jzaleski/multi` (vision-capable), `jzaleski/transcription` (transcription)

---

## Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `HOST` | Bind address | `127.0.0.1` (set `0.0.0.0` for LAN, or `0.0.0.0,::` for dual-stack IPv4/IPv6) |
| `PORT` | Network port | `8080` (text/multi), `8765` (transcription) |
| `MODEL` | Override model path (text/multi) or Whisper model name | derived from quantization (text/multi), `turbo` (transcription) |
| `DEVICE` | Compute device for Whisper transcription (`auto`, `mps`, `cuda`, `cpu`) | `auto` |
| `MODELS_DIR` | Directory for downloaded GGUF and Hugging Face (`--vllm`) models (`${MODELS_DIR}/<namespace>/<model-name>`) | `~/.cache/models` |
| `CTX_SIZE` | Context window size in tokens | `65536` |
| `GPU_MEMORY_UTILIZATION` | vLLM GPU memory fraction for `multi --vllm` | `0.60` |
| `VLLM_TOOL_CALL_PARSER` | Override vLLM tool-call parser for `multi --vllm` | `qwen4` (Linux/CUDA), `qwen3_coder` (macOS/Metal) |
| `VLLM_REASONING_PARSER` | Override vLLM reasoning parser for `multi --vllm` | `qwen4` (Linux/CUDA), `qwen3` (macOS/Metal) |
| `VLLM_CHAT_TEMPLATE` | Override `--chat-template` path for `multi --vllm` | built-in (Linux/CUDA), `<model-dir>/tokenizer-compat/chat_template.jinja` (macOS/Metal) |
| `N_GPU_LAYERS` | Layers offloaded to GPU | `-1` (all) |
| `THREADS` | CPU threads for inference | `8` |

Model-specific parameters (quantization, context size, sampling settings, etc.) are configured via flags in `bin/run-model`.

---

## Architecture

```
┌────────────────────────────────────────────────────────────────────────┐
│                             bin/run-model                              │
│               (Unified CLI: text, multi, transcription)                │
└───────────────┬────────────────────────┬───────────────────────────────┘
                │                        │                               │
    ┌───────────┴──────────┐ ┌───────────┴──────────┐       ┌────────────┴─────────────┐
    │ llama-server (text)  │ │llama-server (vision) │       │ lib/whisper_server.py    │
    │ HOST:8080            │ │HOST:8080             │       │ HOST:8765                │
    │ Mistral Small 24B    │ │Qwen4-35B-A3B         │       │ OpenAI Whisper Turbo     │
    │ alias: jzaleski/text │ │+ mmproj (F16)        │       │ /v1/audio/transcriptions │
    │ (Q4/Q6/Q8, 64K ctx)  │ │alias: jzaleski/multi │       │ (MPS / CUDA / CPU)       │
    │                      │ │(Q4/Q6/Q8, 64K ctx)   │       │                          │
    └──────────────────────┘ └──────────────────────┘       └──────────────────────────┘
```

On both Linux/CUDA and macOS/Apple Silicon, `bin/run-model` delegates to modular backend runners under `lib/` (`lib/run-model-llama-dot-cpp.sh`, `lib/run-model-vllm.sh`, `lib/run-model-whisper.sh`). With `--vllm`, `bin/run-model multi --vllm` launches `vllm serve` under the same `jzaleski/multi` alias (`--max-model-len 65536`, `GPU_MEMORY_UTILIZATION=0.60`, `HOST="0.0.0.0,::"` normalized to `--host ::`):
- **Linux/CUDA (DGX Spark GB10):** serves `primitive-ai/Qwen4-35B-A3B-NVFP4A16` (shared INT4 `lm_head`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` parsers, Rust frontend; vision requires NVIDIA driver R595+, pass `-- --language-model-only` on R580).
- **macOS/Apple Silicon (`vllm-metal`):** serves `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint) with auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja` co-located in the model dir) and `qwen3_coder`/`qwen3` parsers (currently text-only without MTP or prefix caching pending upstream `vllm-metal#1485`, while vision and MTP weights are already included on disk).

All GGUF and Hugging Face checkpoints use `${MODELS_DIR}/<namespace>/<model-name>` (default `~/.cache/models`), keeping `unsloth/...`, `primitive-ai/...`, and `mlx-community/...` collision-free.

---

## Opencode Agent Architecture

```
                               ┌───────────────────────────┐
                               │         executive         │ (mode: primary)
                               │ Cross-functional / KPI    │
                               │ orchestrator & human      │
                               │ escalation gatekeeper     │
                               └─────────────┬─────────────┘
                                             │ subagent (flat depth-1 preferred)
     ┌───────────┬──────────┬──────────┬─────┴─────┬───────────┬───────────┬──────────┐
     ▼           ▼          ▼          ▼           ▼           ▼           ▼          ▼
┌──────────┐┌──────────┐┌────────┐┌──────────┐┌──────────┐┌─────────┐┌───────────┐┌────────┐
│ engineer ││ analyst  ││product ││ quality  ││ security ││ support ││ marketing ││ design │
│(default) ││(mode:all)││(mode:  ││(mode:all)││(mode:all)││(mode:   ││(mode:all) ││(mode:  │
│Path A/B/C││ingest →  ││ all)   ││E2E / cov ││secrets / ││ all)    ││KPI/growth ││ all)   │
│lifecycle ││analyze → ││backlog ││Playwr. / ││CVEs /    ││bugs/info││research & ││UX/UI & │
│          ││report    ││& hand. ││curl/CLI  ││authz     ││triage   ││facilitate ││WCAG AA │
└────┬─────┘└────┬─────┘└───┬────┘└────┬─────┘└────┬─────┘└────┬────┘└─────┬─────┘└───┬────┘
     └───────────┴──────────┴──────────┴───────────┴───────────┴───────────┴──────────┘
             Direct user entrypoints AND peer tag-in via subagent (DAG, depth ≤ 3)
                                             │
                                             ▼
   ┌───────────────────────────────────────────────────────────────────────────────────┐
   │                           Local LLM Providers (V2)                                │
   │                                                                                   │
   │ ┌──────────────────────────────────────┐ ┌──────────────────────────────────────┐ │
   │ │ local-multi                          │ │ local-text                           │ │
   │ │ http://server-hostname-or-ip:8081/v1 │ │ http://server-hostname-or-ip:8082/v1 │ │
   │ │ • jzaleski/multi (text+image, 64K)   │ │ • jzaleski/text (text-only, 64K)     │ │
   │ └──────────────────────────────────────┘ └──────────────────────────────────────┘ │
   └───────────────────────────────────────────────────────────────────────────────────┘
```

The OpenCode V2 configuration (`home/.config/opencode/opencode.json`) defines two local OpenAI-compatible `providers` templated with a `server-hostname-or-ip` placeholder in `settings.baseURL` (replace with `localhost` or an actual hostname/IP):
- **`local-multi`** (`http://server-hostname-or-ip:8081/v1`) → **`jzaleski/multi`**: Qwen4-35B-A3B with F16 multimodal projector, 65,536 token context (57,344 input, 8,192 output), `capabilities.input: ["text", "image"]`, `tools: true`.
- **`local-text`** (`http://server-hostname-or-ip:8082/v1`) → **`jzaleski/text`**: Mistral-Small 3.2 24B Instruct, 65,536 token context (57,344 input, 8,192 output), `capabilities.input: ["text"]`, `tools: true`.

Both providers are unopinionated about network topology — the `HOST` env var governs whether the underlying server binds to `127.0.0.1` (local-only) or `0.0.0.0` (LAN-reachable). If opencode runs on a different machine than the server, edit `settings.baseURL` in `opencode.json` (e.g. `http://192.168.1.50:8082/v1`).

### Disabled Providers, Built-in Agents & V2 Runtime Settings

`home/.config/opencode/opencode.json` uses native OpenCode V2 configuration keys:
- **`policies`**: Denies `provider.use` for `huggingface`, `opencode`, `openai`, and `vllm`.
- **`agents`**: Disables built-in `agents.build.disabled: true` and `agents.plan.disabled: true` — only the 9 custom agents (`executive`, `engineer`, `analyst`, `product`, `quality`, `security`, `support`, `marketing`, `design`) are active, with `default_agent: "engineer"`.
- **`update`**: Set to `"disable"` (manual updates only).
- **`experimental.subagent_depth`**: Set to `3` so flat orchestration (`executive` → specialist) and bounded peer tag-in DAGs (e.g., `executive` → `product` → `engineer` → `general`) have headroom while V2 `permissions` mechanically deny upward (`executive`) and self recursion.

### MCP Integrations

MCP integrations are declared under `mcp.servers` in `opencode.json` and **disabled by default** (`"disabled": true`):

| Integration | Type | Command / URL |
|-------------|------|---------------|
| AWS API | local | `uvx mcp-proxy-for-aws@latest https://aws-mcp.YOUR_AWS_REGION.api.aws/mcp --metadata AWS_REGION=YOUR_AWS_REGION --profile YOUR_AWS_PROFILE` |
| Chrome DevTools | local | `npx -y chrome-devtools-mcp@latest` |
| Figma | remote | `https://mcp.figma.com/mcp` |
| Google Cloud | local | `npx -y @google-cloud/gcloud-mcp` |
| GitHub | remote | `https://api.githubcopilot.com/mcp/` |
| Jira | remote | `https://mcp.atlassian.com/v2/mcp` |
| Playwright | local | `npx @playwright/mcp@latest --browser chromium` |
| Sentry | remote | `https://mcp.sentry.dev/mcp` |
| Vercel | remote | `https://mcp.vercel.com/v1/mcp` |

Set `"disabled": false` in `opencode.json` to activate. Chrome DevTools, Playwright, and Google Cloud's `npx` commands require Node.js/npm on `PATH` — not installed by the bootstrap system. GitHub requires a Personal Access Token in headers. Figma and Sentry authenticate via OAuth on first use. Agents gracefully fall back to local CLI tools (`gh`, `curl`, Playwright CLI, repo `docs/`) when MCP servers are disabled.

### Model Curator Plugin

`home/.config/opencode/plugins/model-curator/index.js` curates the model picker from a single `ctx.model.transform`: drops models not in `options.allowlists[providerID]` (providers without an entry keep everything), strips a trailing region marker such as `(Global)` when `options.stripRegion` is `true`, appends ` [options.labels[providerID]]` to display names, and orders by name via synthetic `time.released` values unless `options.alphabetize` is `false`.

- OpenCode's built-in config plugin re-applies a config model's `name` in a model transform that runs after user plugins, so a configured `name` always overrides the label. Config-defined models that should be labeled omit `name` (display falls back to the model ID) or include the label in the name themselves
- Verify against a fresh server: `opencode api get /api/model --standalone | jq -r '.data[] | "\(.providerID)/\(.id) => \(.name)"'`

### Opencode Wrapper

`home/.local/lib/opencode.sh` wraps the OpenCode 2.x `opencode` CLI. It is aliased via `home/.jzaleski/init/rc5/opencode.bash`, which is sourced via `home/.jzaleskirc` by the bootstrap system.

- Always adds `--standalone` (private server) for the TUI, `run`, and `mini`, unless `--standalone`/`--server` is passed; other subcommands pass through untouched
- Clears `recent`, `favorite`, and `variant` in OpenCode's `model.json` on each invocation (configurable via `RESET_OPENCODE_HISTORY`)
- Drops the current directory's saved tabs from `tui/tabs.json` on a fresh TUI launch, so it opens without restoring prior tabs; skipped when resuming with `--continue`/`-c` or `--session`/`-s` (configurable via `RESET_OPENCODE_TABS`)
- Layers `.opencode-config` (JSON: `model`, `agent`) from `~` → repo root → current directory (closest wins) and exports the result as `OPENCODE_CONFIG_CONTENT` (`agent` → `default_agent`). A pre-existing `OPENCODE_CONFIG_CONTENT` and TUI `--model`/`-m`/`--agent` flags override the files; invalid JSON logs a warning to stderr and is otherwise ignored. Unlike `.last-opencode-session` (per-user, gitignored), `.opencode-config` is meant to be committed
- `--standalone` is required for config content to apply: a private server inherits the wrapper's environment, the shared background service does not
- Persists the last top-level session ID (via `opencode session list --format json`) to `.last-opencode-session` in the git repo root; `--continue`/`-c` resumes it via `--session <id>`
- Sets default CLI config via `OPENCODE_CLI_CONFIG_CONTENT` (tabs mode `auto` by default, `{"tabs":{"mode":"auto"}}`), while merging any pre-existing `OPENCODE_CLI_CONFIG_CONTENT` overrides
- Required binaries (all installed via bootstrap): `jq`, `opencode`; `git` optional

---

## Bootstrap System

The bootstrap system sets up the local development environment:

```bash
bin/bootstrap                               # Interactive
ASSUME_YES=true bin/bootstrap               # Non-interactive
```

Bootstrap scripts are defined as an explicit ordered array in `bin/bootstrap` and live alongside it in `bin/`:

| Script | Purpose |
|--------|---------|
| `bin/install-dependencies` | Installs Homebrew (if missing) and base packages (`ag`, `btop`, `cmake`, `curl`, `git`, `gitleaks`, `jq`, `htop`, `llama.cpp`, `nvtop`, `openssl`, `osv-scanner`, `readline`, `sqlite`, `wget`, `zsh`) |
| `bin/configure-git` | Configures global git settings — sets `core.excludesfile` to `~/.gitignore` if not already set |
| `bin/configure-python` | Sets up `pyenv` at `~/.pyenv`, installs Python version from `.default-python-version` (`3.12.16`), and installs pip packages from `requirements.txt` (`huggingface_hub`, `openai-whisper`, `torch`); appends `.jzaleskirc` sourcing to `~/.bashrc` and `~/.zshrc` |
| `bin/configure-opencode` | Adds the `anomalyco/tap` Homebrew tap (if not already tapped) and trusts and installs/upgrades `anomalyco/tap/opencode-v2`; disables the shared background service (`opencode service set disabled true`) so CLI sessions run with private servers; pre-dismisses the TUI's "Getting started" sidebar card; appends `.jzaleskirc` sourcing to `~/.bashrc` and `~/.zshrc` |
| `bin/configure-llama-dot-cpp` | Sources and configures `~/.jzaleski/init/rc3/cuda.bash` in `~/.bashrc` and `~/.zshrc` via `.jzaleskirc` when CUDA is present; clones and compiles upstream `llama.cpp` locally (Metal on Apple Silicon, CUDA on NVIDIA) and installs symlinks for `llama-server` and `llama-cli` in `~/.local/bin/` (guarded by `EXTENDED_BOOTSTRAP=true`) |
| `bin/configure-vllm` | Guarded by `EXTENDED_BOOTSTRAP=true` (skips with zero side effects when unset, on Intel macOS, or on unsupported OSes); creates/updates an isolated venv at `~/.local/share/vllm/venv` (recreating it automatically if its Python `major.minor` mismatches the active Python) and symlinks `~/.local/bin/vllm`. On **Linux/CUDA**: installs vLLM (`>= 0.36.0` stable or matching-arch CUDA nightly wheel) and preloads FlashInfer kernels (non-fatal). On **macOS Apple Silicon (`arm64`)**: clones/updates `vllm-project/vllm-metal` at `~/src/vllm-project/vllm-metal`, installs the paired `vllm` macOS arm64 core wheel, editable `vllm-metal[build]`, and pinned Torch requirements, and compiles native Metal/NAX shaders |

To run only a subset of scripts, use `BOOTSTRAP_SCRIPTS`:
```bash
BOOTSTRAP_SCRIPTS="configure-git,configure-opencode" bin/bootstrap
```
To skip specific scripts, use `BOOTSTRAP_SKIP`:
```bash
BOOTSTRAP_SKIP="install-dependencies" bin/bootstrap
```

---

## Performance

- GPU acceleration enabled with flash attention by default (`--flash-attn on`)
- Standard quantization: `4` (default), `5`, `6`, `8` via `-q / --quantization`
- KV cache quantization: `q8_0` for text, `f16` for multi
- Universal context size: `65536` (64K tokens) by default; override with `-c <size>` or `CTX_SIZE` (up to 131072 for `text`, 262144+ for `multi`)
- Batch/ubatch: `2048` / `1024` (text), `2048` / `512` (multi)
- Memory optimizations:
  - `--load-mode mmap`: memory-maps model weights efficiently with lazy-mode off
  - `--parallel 1`
  - `--fit off`
- Observability:
  - `--metrics` (Prometheus endpoint at `/metrics`, default: disabled)
  - `--slots` (slots monitoring endpoint at `/slots`, default: disabled)
  - `-v, --verbosity <n>` (log verbosity level, default: 3)
- Purpose-specific tuning:
  - `text` (Mistral Small 3.2 24B): `temp=0.15`, `top-k=-1`, `top-p=1.00`, `--jinja`, self-contained BF16 mmproj, `--cache-ram 8192`, speculative decoding defaults to `ngram-mod` (`--spec-ngram-mod-n-match 16 --spec-ngram-mod-n-min 4 --spec-ngram-mod-n-max 16`), or `draft-simple` when draft model is provided
  - `multi` (Qwen4-35B-A3B): `temp=1.0`, `top-k=20`, `top-p=0.95`, `min-p=0.0`, `--reasoning on`, `--reasoning-effort high`, `--chat-template-kwargs '{"reasoning_effort":"high"}'`; native `draft-mtp` speculative decoding (`--spec-draft-n-max 2`) and self-contained BF16 mmproj (`<tag>.mmproj`)
  - `transcription` (Whisper): auto-detects `cuda` -> `mps` -> `cpu`, disables FP16 on CPU, thread-safe transcription mutex

## Troubleshooting

**Model not loading**: Verify RAM (16GB+), GPU/VRAM, model name and quantization.

**Connection failures**: Verify llama-server or whisper-server is running.

**Performance issues**: Enable flash attention, reduce context size, adjust quantization.

## What to Avoid

- Do not modify model defaults without clear reason — quantization levels and context sizes are tuned for specific hardware profiles
- Do not change port allocations without updating all dependent configurations
- Do not skip `set -e` error handling in shell scripts
