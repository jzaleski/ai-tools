# AGENTS.md

Guidelines for agentic coding tools in this repository.

## Project Overview

Unified utilities for running local AI models: `llama-server`, `vllm serve`, and `omlx serve` for text and multimodal LLM inference, a persistent Python server for OpenAI-compatible Whisper audio transcription, and a stdlib-only live endpoint validator (`bin/test-model`).

All model hosting is unified behind `bin/run-model` backed by modular per-tier Bash profiles under `lib/models/`:
- **`jzaleski/high`** (`high`): Flagship multimodal reasoning tier (Mac Studio M3 Ultra) running on port 8080 (default), selectable via `--family <glm|deepseek>` (or `FAMILY`):
  - **`--family glm` (default):** GLM-5.3-Flash 320B-A18B (`unsloth/GLM-5.3-Flash-GGUF`) with 6-shard Q4 default (`UD-Q4_K_XL`, up to 8-shard `Q8_0`), required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), F16 KV cache, `24` threads / `2048` ubatch, `--lazy-mode off`, `reasoning_effort` preservation (`high` default), and native MTP speculative decoding enabled by default (`draft-mtp`, max `2`).
  - **`--family deepseek`:** DeepSeek-V4.1-Flash-1214 (`unsloth/DeepSeek-V4.1-Flash-1214-GGUF`, MoE + Engram conditional memory) with 9-shard Q4 default (`UD-Q4_K_XL`, up to 9-shard mainline-compatible `Q8_0`; `-q 5` and `-q 6` rejected), required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), F16 KV cache, `24` threads / `2048` ubatch, `--load-mode mmap`, `--lazy-mode on`, `--override-tensor per_layer_token_embd.weight=CPU`, `{"reasoning_effort":75}` default (`--no-reasoning` → `{"enable_thinking":false}`), and opt-in speculative decoding (`--speculative` → `draft-mtp`, max `2`).
- **`jzaleski/medium`** (`medium`): Qwen4-35B-A3B (`unsloth/Qwen4-35B-A3B-GGUF`) running on port 8080 with a 2-part GGUF split, required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), F16 KV cache, `reasoning_effort` preservation (`high` default), and `draft-mtp` speculative decoding (`--spec-draft-n-max 2`, optional external `MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf`). Also supports `--vllm` (cross-platform) and `--omlx` (Apple Silicon `arm64`):
  - **Linux/CUDA (`--vllm`, DGX Spark GB10):** defaults to `Qwen/Qwen4-35B-A3B-FP8` (`GPU_MEMORY_UTILIZATION=0.75`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` parsers, Rust frontend). Explicit `-m primitive-ai/Qwen4-35B-A3B-NVFP4A16` automatically adds `--quantization-config '{"targets":{"*lm_head":{"weight":"int4_per_group_32_asym"}}}'`; custom `-m` repos omit checkpoint-specific overrides.
  - **macOS/Apple Silicon (`--vllm`, `vllm-metal`):** `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint), auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja` co-located in the model dir), `--max-model-len 65536`, `GPU_MEMORY_UTILIZATION=0.50`, and `qwen3_coder`/`qwen3` parsers (overridable via `VLLM_TOOL_CALL_PARSER`/`VLLM_REASONING_PARSER`, chat template via `VLLM_CHAT_TEMPLATE`; currently text-only without MTP or prefix caching pending upstream `vllm-metal#1485`, while vision and MTP weights are already included on disk).
  - **macOS/Apple Silicon (`--omlx`, `jundot/omlx`):** serves the same `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` checkpoint (sharing `${MODELS_DIR}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp` with `--vllm` and staged via symlink in `~/.omlx/run-model-dir`) on `HOST:8080`, atomically writing `~/.omlx/model_settings.json` (`version: 4`, `model_alias: "jzaleski/medium"`, `max_context_window: 65536`, Qwen4 sampling, `mtp_enabled`, `thinking_budget_tokens: 12288`) with paged SSD KV cache (`~/.omlx/cache`) and `8GB` hot cache.
- **`jzaleski/low`** (`low`): Gemma 4 26B-A4B (`unsloth/gemma-4-26B-A4B-it-GGUF`) running on port 8080. Low-latency multimodal tier (32 GB RTX 5090 / Mac Studio) with single-file Q4 default (`gemma-4-26B-A4B-it-UD-Q4_K_XL.gguf`), required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), `q8_0` KV cache, thinking disabled by default (`--reasoning off`, `--chat-template-kwargs '{"enable_thinking":false}'`), and opt-in `--reasoning on` (`'{"enable_thinking":true}'`) and `--speculative` (`draft-mtp`, optional `MTP/mtp-gemma-4-26B-A4B-it-Q8_0.gguf`).
- **`jzaleski/text`** (`text`, default): Mistral-Small 3.2 24B Instruct (`unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF`) running on port 8080 (default). High-throughput text generation and coding model with Jinja templating, flash attention, `q8_0` KV cache, `--cache-ram 8192`, optional local `.mmproj` support, and speculative decoding via `draft-simple` (when draft model provided) or `ngram-mod`.
- **`jzaleski/transcription`** (`transcription`): Persistent OpenAI-compatible Whisper HTTP server running on port 8765 (`lib/whisper_server.py`). Supports `/v1/audio/transcriptions`, `/health`, and `/v1/models` with hardware-accelerated inference (`cuda` -> `mps` -> `cpu`).

All LLM tiers (`high`, `medium` GGUF, `low`, `text`) support standard quantizations (`-q 2|3|4|5|6|8`, defaulting to `4`; `high --family deepseek` supports `2|3|4|8` and rejects `5|6`), universal default context (`65536` tokens, overrideable via `-c / --ctx-size` or `CTX_SIZE`), and `--load-mode mmap` / `--parallel 1` memory settings. Bind address is controlled by the `HOST` env var (default `127.0.0.1`; set `HOST=0.0.0.0` to expose on the LAN, or `HOST=0.0.0.0,::` for dual-stack IPv4/IPv6). Listen ports default to `8080` (LLMs) and `8765` (transcription), overrideable via `PORT` or `-p / --port`. All server launchers and clients (`opencode`, `curl`, `bin/test-model`) operate keylessly on both loopback and LAN binds (under `--omlx`, non-loopback binds configure `auth.allow_unauthenticated_inference: true` in `~/.omlx/settings.json` with an ephemeral server key when needed so `/v1/*` inference remains keyless).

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
│   ├── configure-omlx                     # Builds jundot/omlx from source into ~/.local/share/omlx/venv with Metal kernels and symlinks ~/.local/bin/omlx (macOS Apple Silicon, EXTENDED_BOOTSTRAP=true)
│   ├── configure-vllm                     # Installs vLLM into isolated venv ~/.local/share/vllm/venv and symlinks ~/.local/bin/vllm (Linux/CUDA & macOS Apple Silicon, EXTENDED_BOOTSTRAP=true)
│   ├── download-model                     # Downloads a single GGUF/mmproj file from Hugging Face via curl
│   ├── run-model                          # Unified model launcher (CLI orchestrator for high, medium, low, text, transcription)
│   └── test-model                         # Stdlib-only live endpoint smoke and capability validator
├── lib/                                   # Model profiles, backend runners, and supporting server libraries
│   ├── models/                            # Per-tier/purpose declarative Bash profiles
│   │   ├── high.sh                        # jzaleski/high (GLM-5.3-Flash 320B-A18B & DeepSeek-V4.1-Flash-1214)
│   │   ├── medium.sh                      # jzaleski/medium (Qwen4-35B-A3B: llama.cpp + vLLM Linux/Darwin + oMLX Darwin arm64)
│   │   ├── low.sh                         # jzaleski/low (Gemma 4 26B-A4B)
│   │   ├── text.sh                        # jzaleski/text (Mistral-Small 3.2 24B Instruct)
│   │   └── transcription.sh               # jzaleski/transcription (Whisper Turbo)
│   ├── run-model-llama-dot-cpp.sh         # llama-server / llama-cli & --download-only backend for high, medium, low, text
│   ├── run-model-omlx.sh                  # oMLX backend for medium --omlx on macOS/Apple Silicon
│   ├── run-model-vllm.sh                  # vLLM backend for medium --vllm on Linux/CUDA and macOS/Apple Silicon
│   ├── run-model-whisper.sh               # Whisper transcription backend
│   └── whisper_server.py                  # Persistent OpenAI-compatible Whisper HTTP server
├── tests/                                 # Test suites
│   ├── test_model_smoke.py                # Offline mock-server unit tests for bin/test-model
│   ├── test_omlx.sh                       # Offline stub-based test harness for bin/configure-omlx and bin/run-model medium --omlx
│   ├── test_opencode_agents_skills.py     # OpenCode V2 structural contract tests (opencode.json, 9 agents, 21 skills)
│   ├── test_opencode_wrapper.sh           # Stub-based test harness for the opencode wrapper
│   ├── test_run_model.sh                  # CLI test harness for bin/run-model and lib/models/*.sh
│   ├── test_vllm.sh                       # Offline stub-based test harness for bin/configure-vllm and bin/run-model medium --vllm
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

Scripts in `bin/` bind to `127.0.0.1` by default; set `HOST=0.0.0.0` to expose on the LAN. `run-model` launches models by purpose (`high`, `medium`, `low`, `text`, `transcription`; default `text`), with optional quantization (`-q 2|3|4|5|6|8`, default `4`):

```bash
./bin/run-model                                                   # text generation (Mistral 24B, Q4, port 8080)
./bin/run-model text -q 6                                         # text generation, Q6 quantization
./bin/run-model high                                              # flagship multimodal reasoning (GLM-5.3-Flash, Q4, port 8080)
./bin/run-model high --family deepseek -q 8 -c 131072             # high tier DeepSeek-V4.1-Flash-1214 (Q8_0, 128K ctx)
./bin/run-model medium                                            # medium multimodal tier (Qwen4-35B-A3B, Q4, port 8080; default llama.cpp)
./bin/run-model medium --llama-cpp                                # explicit llama.cpp backend selection
./bin/run-model medium --vllm                                     # medium tier via vLLM (FP8 on Linux/CUDA, oQ4e-mtp on macOS/Metal)
./bin/run-model medium --omlx                                     # medium tier via oMLX on Apple Silicon (oQ4e-mtp, MTP, paged SSD KV cache)
HOST="0.0.0.0,::" ./bin/run-model medium --vllm -p 8081 -c 262144 # dual-stack vLLM server (port 8081, 256K ctx)
HOST="0.0.0.0,::" ./bin/run-model medium --omlx                   # dual-stack oMLX server (port 8080, keyless LAN)
./bin/run-model low                                               # low-latency multimodal tier (Gemma 4 26B-A4B, Q4, port 8080)
./bin/run-model high --download-only                              # pre-download GLM-5.3-Flash GGUF shards + mmproj via llama.cpp
./bin/run-model high --family deepseek --download-only            # pre-download DeepSeek-V4.1-Flash-1214 shards + mmproj via llama.cpp
./bin/run-model medium --omlx --download-only                     # pre-download MLX-VLM checkpoint (shared with --vllm)
./bin/run-model transcription                                     # Whisper transcription server (port 8765)
./bin/run-model --cli text                                        # drop into interactive llama-cli
HOST=0.0.0.0 ./bin/run-model text                                 # expose on LAN (keyless)
./bin/test-model medium --url http://127.0.0.1:8080/v1            # validate live OpenAI-compatible endpoint
```

Test with:
```bash
bash tests/test_run_model.sh                  # run-model & lib/models/*.sh CLI test harness
bash tests/test_vllm.sh                       # offline stub-based tests for bin/configure-vllm and bin/run-model medium --vllm (Linux & macOS)
bash tests/test_omlx.sh                       # offline stub-based tests for bin/configure-omlx and bin/run-model medium --omlx (Darwin arm64)
bash tests/test_opencode_wrapper.sh           # opencode wrapper test harness (stubbed opencode, 29 assertions)
python3 -m unittest discover -s tests         # Whisper server, OpenCode V2 contracts, and bin/test-model smoke tests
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
- Ports: 8080 (`high`/`medium`/`low`/`text` LLMs), 8765 (`transcription`)
- Aliases: `jzaleski/high` (high), `jzaleski/medium` (medium), `jzaleski/low` (low), `jzaleski/text` (text), `jzaleski/transcription` (transcription)

---

## Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `FAMILY` | Model family selector for supported tiers (`high`: `glm` or `deepseek`; rejected elsewhere) | `glm` (`high`), unset elsewhere |
| `HOST` | Bind address | `127.0.0.1` (set `0.0.0.0` for LAN, or `0.0.0.0,::` for dual-stack IPv4/IPv6) |
| `PORT` | Network port | `8080` (`high`/`medium`/`low`/`text`), `8765` (`transcription`) |
| `MODEL` | Override model path/repo (`high`/`medium`/`low`/`text`) or Whisper model name | derived from quantization (`high`/`medium`/`low`/`text`), `turbo` (`transcription`) |
| `DEVICE` | Compute device for Whisper transcription (`auto`, `mps`, `cuda`, `cpu`) | `auto` |
| `GPUS` | Comma-separated GPUs for `llama.cpp` and `transcription` (`-g/--gpus`: index, name substring, or GPU UUID; first is primary); resolved via `nvidia-smi` to `CUDA_VISIBLE_DEVICES` (`all` disables pinning; for `transcription`, applies when `--device` is `cuda` or `auto`) | unset |
| `MODELS_DIR` | Directory for downloaded GGUF and Hugging Face (`--vllm` / `--omlx`) models (`${MODELS_DIR}/<namespace>/<model-name>`) | `~/.cache/models` |
| `CTX_SIZE` | Context window size in tokens | `65536` |
| `OVERRIDE_TENSOR` | Override tensor buffer placement (`llama-server --override-tensor`) | `per_layer_token_embd.weight=CPU` (`high --family deepseek`), unset elsewhere |
| `GPU_MEMORY_UTILIZATION` | vLLM GPU memory fraction | `0.50` (`medium --vllm`), `0.90` (`low --vllm`) |
| `VLLM_TOOL_CALL_PARSER` | Override vLLM tool-call parser for `medium --vllm` | `qwen4` (Linux/CUDA), `qwen3_coder` (macOS/Metal) |
| `VLLM_REASONING_PARSER` | Override vLLM reasoning parser for `medium --vllm` | `qwen4` (Linux/CUDA), `qwen3` (macOS/Metal) |
| `VLLM_CHAT_TEMPLATE` | Override `--chat-template` path for `medium --vllm` | built-in (Linux/CUDA), `<model-dir>/tokenizer-compat/chat_template.jinja` (macOS/Metal) |
| `THINKING_BUDGET` | Thinking-budget loop guard tokens (`thinking_budget_tokens`) for `medium --omlx` | `12288` |
| `OMLX_HOT_CACHE_MAX_SIZE` | oMLX hot cache max size (`--hot-cache-max-size`) for `medium --omlx` | `8GB` |
| `OMLX_CACHE_DIR` | oMLX paged SSD KV cache directory (`--paged-ssd-cache-dir`) for `medium --omlx` | `~/.omlx/cache` |
| `OMLX_NO_CACHE` | Set to `true` to disable oMLX paged SSD KV cache (`--no-cache`) | `false` |
| `OMLX_ADMIN` | Set to `true` to enable the oMLX web admin & chat UI (`/admin`, `/admin/chat`) | `false` (`--headless`) |
| `LLAMA_WEBUI` | Set to `true` to enable the `llama-server` built-in chat web UI (`--webui`) | `false` (`--no-webui`) |
| `OMLX_HOME` | Base state directory (`--base-path`) for `omlx serve` (`model_settings.json`, `cache/`, `run-model-dir/`) | `~/.omlx` |
| `OMLX_MODEL_DIR` | Dedicated staging directory (`--model-dir`) for active `medium --omlx` model symlink | `~/.omlx/run-model-dir` |
| `OMLX_VENV_DIR` | Isolated Python virtual environment path for `bin/configure-omlx` and `lib/run-model-omlx.sh` | `~/.local/share/omlx/venv` |
| `OMLX_DIR` | Source checkout path for `jundot/omlx` used by `bin/configure-omlx` | `~/src/jundot/omlx` |
| `OMLX_SKIP_KERNELS` | Set to `true` to skip native custom Metal kernel compilation in `bin/configure-omlx` | unset |
| `N_GPU_LAYERS` | Layers offloaded to GPU | `-1` (all) |
| `THREADS` | CPU threads for inference | `24` (`high`), `8` (others) |
| `PARALLEL` | Parallel decoding slots (`llama-server --parallel`) | `1` |
| `FIT` | Auto-fit unset model args to device memory (`llama-server --fit`) | `off` (`high`/`low`/`text`), unset (`medium`) |
| `WHISPER_WORKERS` | Concurrent Whisper model worker instances (`whisper_server.py --workers`) | `1` |
| `TEST_MODEL_URL` | Default base URL override for `bin/test-model` | `http://127.0.0.1:8080/v1` (LLMs), `http://127.0.0.1:8765` (`transcription`) |
| `TEST_MODEL_<TIER>_URL` | Per-tier URL override for `bin/test-model --all` (`HIGH`, `MEDIUM`, `LOW`, `TEXT`, `TRANSCRIPTION`) | unset |

Model-specific parameters (quantization, context size, sampling settings, etc.) are defined per tier in `lib/models/{high,medium,low,text,transcription}.sh` and overridable via flags in `bin/run-model`.

---

## Architecture

```
┌────────────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                              bin/run-model                                             │
│                            (Unified CLI: high, medium, low, text, transcription)                       │
└──────────────────────────┬──────────────────────────────┬─────────────────────────┬────────────────────┘
                           │ sources lib/models/<tier>.sh │                         │
         ┌─────────────────┴──────────┐                   │                         │
         ▼                            ▼                   ▼                         ▼
┌────────────────────────┐  ┌───────────────────┐  ┌──────────────────────┐  ┌───────────────────────────┐
│ llama-server (LLMs)    │  │ vllm serve        │  │ omlx serve           │  │ lib/whisper_server.py     │
│ HOST:8080              │  │ HOST:8080         │  │ HOST:8080 (macOS)    │  │ HOST:8765                 │
│ • high: GLM-5.3-Flash /│  │ • medium --vllm   │  │ • medium --omlx      │  │ • transcription:          │
│   DeepSeek-V4.1-Flash  │  │   (jzaleski/medium│  │   (jzaleski/medium   │  │   OpenAI Whisper Turbo    │
│   (jzaleski/high)      │  │   Linux FP8 /     │  │   oQ4e-mtp + MTP +   │  │   (jzaleski/transcription)│
│ • medium: Qwen4-35B-A3B│  │   macOS oQ4e-mtp) │  │   paged SSD KV cache)│  │   /v1/audio/transcriptions│
│   (jzaleski/medium)    │  └───────────────────┘  └──────────────────────┘  │   (MPS / CUDA / CPU)      │
│ • low: Gemma 4 26B-A4B │                                                   └───────────────────────────┘
│   (jzaleski/low)       │
│ • text: Mistral 24B    │
│   (jzaleski/text)      │
└────────────────────────┘
```

On both Linux/CUDA and macOS/Apple Silicon, `bin/run-model` sources `lib/models/<purpose>.sh` and delegates to modular backend runners under `lib/` (`lib/run-model-llama-dot-cpp.sh`, `lib/run-model-vllm.sh`, `lib/run-model-omlx.sh`, `lib/run-model-whisper.sh`). With `--vllm`, `bin/run-model medium --vllm` launches `vllm serve` under the `jzaleski/medium` alias (`--max-model-len 65536`, `HOST="0.0.0.0,::"` normalized to `--host ::`):
- **Linux/CUDA (DGX Spark GB10):** defaults to `Qwen/Qwen4-35B-A3B-FP8` (`GPU_MEMORY_UTILIZATION=0.75`, `--enable-prefix-caching`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` parsers, Rust frontend; vision requires NVIDIA driver R595+, pass `-- --language-model-only` on R580). Explicit `-m primitive-ai/Qwen4-35B-A3B-NVFP4A16` automatically adds `--quantization-config '{"targets":{"*lm_head":{"weight":"int4_per_group_32_asym"}}}'`; custom `-m` repos omit checkpoint-specific overrides.
- **macOS/Apple Silicon (`vllm-metal`):** serves `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint, `GPU_MEMORY_UTILIZATION=0.50`) with auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja` co-located in the model dir) and `qwen3_coder`/`qwen3` parsers (currently text-only without MTP or prefix caching pending upstream `vllm-metal#1485`, while vision and MTP weights are already included on disk).

With `--omlx` on macOS Apple Silicon (`Darwin` + `arm64`), `bin/run-model medium --omlx` dispatches to `lib/run-model-omlx.sh`, shares `${MODELS_DIR}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp` with `--vllm` via a staging symlink in `${OMLX_MODEL_DIR}` (`~/.omlx/run-model-dir`, cleaning stale symlinks without scanning `${MODELS_DIR}` or touching `~/.omlx/models`), atomically updates `${OMLX_HOME}/model_settings.json` (`version: 4`, preserving other models, backing up only on change, failing fast on invalid JSON) with `model_alias: "jzaleski/medium"`, `max_context_window: 65536`, Qwen4 sampling, `mtp_enabled`, `thinking_budget_tokens` (`12288`), and `chat_template_kwargs: {"reasoning_effort":"high"}`, and executes `omlx serve` with paged SSD KV cache (`~/.omlx/cache`), `8GB` hot cache, and `--headless` by default (pass `--admin` or `OMLX_ADMIN=true` to enable `/admin` and `/admin/chat`) on `HOST:8080`.

**Keyless Operation & Remediation:** Loopback binds run without any API key across all backends (and `lib/run-model-omlx.sh` sets `auth.skip_api_key_verification: true` in `${OMLX_HOME}/settings.json` on loopback when no key is configured so `/admin` opens without prompting to create an API key); on non-loopback binds (`0.0.0.0`, `::`, `0.0.0.0,::`, LAN IP, hostname), `lib/run-model-omlx.sh` atomically sets `auth.allow_unauthenticated_inference: true` in `${OMLX_HOME}/settings.json` and supplies an ephemeral server key when needed so `opencode`, `curl`, and `bin/test-model` stay completely keyless. Missing backend binaries emit exact remediation commands (`EXTENDED_BOOTSTRAP=true bin/configure-{llama-dot-cpp,omlx,vllm}` and `bin/configure-python`).

All GGUF and Hugging Face checkpoints use `${MODELS_DIR}/<namespace>/<model-name>` (default `~/.cache/models`), keeping `unsloth/...`, `Qwen/...`, `primitive-ai/...`, and `mlx-community/...` collision-free. `--download-only` works for `llama.cpp` profiles (`high`, `medium`, `low`, `text`), `medium --vllm`, and `medium --omlx`.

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
   ┌──────────────────────────────────────────────────────────────────────────────────┐
   │                             Local LLM Providers (V2)                             │
   │                                                                                  │
   │ ┌────────────────────────┐ ┌────────────────────────┐ ┌────────────────────────┐ │
   │ │ local-high             │ │ local-medium           │ │ local-low              │ │
   │ │ server-hostname-or-ip: │ │ server-hostname-or-ip: │ │ server-hostname-or-ip: │ │
   │ │   server-port/v1       │ │   server-port/v1       │ │   server-port/v1       │ │
   │ │ • jzaleski/high        │ │ • jzaleski/medium      │ │ • jzaleski/low         │ │
   │ │   GLM-5.3 / DeepSeek   │ │   Qwen4-35B-A3B        │ │   Gemma 4 26B-A4B      │ │
   │ │   (text+image, 64K)    │ │   (text+image, 64K)    │ │   (text+image, 64K)    │ │
   │ └────────────────────────┘ └────────────────────────┘ └────────────────────────┘ │
   └──────────────────────────────────────────────────────────────────────────────────┘
```

The OpenCode V2 configuration (`home/.config/opencode/opencode.json`) defines three local OpenAI-compatible `providers` templated with `http://server-hostname-or-ip:server-port/v1` placeholders in `settings.baseURL` (replace `server-hostname-or-ip` with `localhost` or an actual hostname/IP, and `server-port` with the listening port such as `8080`):
- **`local-high`** (`http://server-hostname-or-ip:server-port/v1`) → **`jzaleski/high`**: GLM-5.3-Flash 320B-A18B (`--family glm`, default) or DeepSeek-V4.1-Flash-1214 (`--family deepseek`) with BF16 multimodal projector, 65,536 token context (57,344 input, 8,192 output), `capabilities.input: ["text", "image"]`, `tools: true`.
- **`local-medium`** (`http://server-hostname-or-ip:server-port/v1`) → **`jzaleski/medium`**: Qwen4-35B-A3B with BF16 multimodal projector, 65,536 token context (57,344 input, 8,192 output), `capabilities.input: ["text", "image"]`, `tools: true`.
- **`local-low`** (`http://server-hostname-or-ip:server-port/v1`) → **`jzaleski/low`**: Gemma 4 26B-A4B with BF16 multimodal projector, 65,536 token context (57,344 input, 8,192 output), `capabilities.input: ["text", "image"]`, `tools: true`.

All providers are unopinionated about network topology — the `HOST` env var governs whether the underlying server binds to `127.0.0.1` (local-only) or `0.0.0.0` (LAN-reachable). If opencode runs on a different machine than the server, edit `settings.baseURL` in `opencode.json` (e.g. `http://192.168.1.50:8080/v1`).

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

`home/.config/opencode/plugins/model-curator/index.js` curates the model picker from a single `ctx.model.transform`: inherits missing catalog models onto any provider declaring `"canonical"`, optionally removes all models for providers in `options.excludedProviders`, drops models not in `options.allowlists` (resolving keys by exact provider ID, case-insensitive provider ID, then `canonical` provider ID — providers without an entry keep everything, while `[]` hides the provider's own models without blocking canonical inheritance), strips a trailing region marker such as `(Global)` when `options.stripRegion` is `true`, appends ` [label]` from `options.labels` (same lookup precedence), and orders by name via synthetic `time.released` values unless `options.alphabetize` is `false`.

- OpenCode's built-in config plugin re-applies a config model's `name` in a model transform that runs after user plugins, so a configured `name` always overrides the label. Config-defined models that should be labeled omit `name` (display falls back to the model ID) or include the label in the name themselves
- Verify against a fresh server: `opencode api get /api/model --standalone | jq -r '.data[] | "\(.providerID)/\(.id) => \(.name)"'`

### Opencode Wrapper

`home/.local/lib/opencode.sh` wraps the OpenCode 2.x `opencode` CLI. It is aliased via `home/.jzaleski/init/rc5/opencode.bash`, which is sourced via `home/.jzaleskirc` by the bootstrap system.

- Always adds `--standalone` (private server) for the TUI, `run`, and `mini`, unless `--standalone`/`--server` is passed; other subcommands pass through untouched
- Clears `recent`, `favorite`, and `variant` in OpenCode's `model.json` on each invocation (configurable via `RESET_OPENCODE_HISTORY`)
- Drops the current directory's saved tabs from `tui/tabs.json` on a fresh TUI launch, so it opens without restoring prior tabs; skipped when resuming with `--continue`/`-c` or `--session`/`-s` (configurable via `RESET_OPENCODE_TABS`)
- Layers `.opencode-config` (JSON: `model`, `agent`) from `~` → `<repo-root>/..` → repo root → current directory (closest wins) and exports the result as `OPENCODE_CONFIG_CONTENT` (`agent` → `default_agent`). A pre-existing `OPENCODE_CONFIG_CONTENT` and TUI `--model`/`-m`/`--agent` flags override the files; invalid JSON logs a warning to stderr and is otherwise ignored. Unlike `.last-opencode-session` (per-user, gitignored), `.opencode-config` is meant to be committed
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
| `bin/install-dependencies` | Installs Homebrew (if missing) and base packages (`ag`, `btop`, `cmake`, `curl`, `git`, `gitleaks`, `jq`, `htop`, `nvtop`, `openssl`, `osv-scanner`, `readline`, `sqlite`, `wget`, `zsh`); all 3 LLM engines (`llama.cpp`, `vllm`, `omlx`) are gated behind `EXTENDED_BOOTSTRAP=true` |
| `bin/configure-git` | Configures global git settings — sets `core.excludesfile` to `~/.gitignore` if not already set |
| `bin/configure-python` | Sets up `pyenv` at `~/.pyenv`, installs Python version from `.default-python-version` (`3.12.16`), and installs pip packages from `requirements.txt` (`huggingface_hub`, `openai-whisper`, `torch`); appends `.jzaleskirc` sourcing to `~/.bashrc` and `~/.zshrc` |
| `bin/configure-opencode` | Adds the `anomalyco/tap` Homebrew tap (if not already tapped) and trusts and installs/upgrades `anomalyco/tap/opencode-v2`; disables the shared background service (`opencode service set disabled true`) so CLI sessions run with private servers; pre-dismisses the TUI's "Getting started" sidebar card; appends `.jzaleskirc` sourcing to `~/.bashrc` and `~/.zshrc` |
| `bin/configure-llama-dot-cpp` | Sources and configures `~/.jzaleski/init/rc3/cuda.bash` in `~/.bashrc` and `~/.zshrc` via `.jzaleskirc` when CUDA is present; clones and compiles upstream `llama.cpp` locally (Metal on Apple Silicon, CUDA on NVIDIA) and installs symlinks for `llama-server` and `llama-cli` in `~/.local/bin/` (guarded by `EXTENDED_BOOTSTRAP=true`) |
| `bin/configure-omlx` | Guarded by `EXTENDED_BOOTSTRAP=true` and Apple Silicon macOS (`Darwin` + `arm64`; clean no-op with exit `0` and zero side effects on Linux, Intel macOS, or when `EXTENDED_BOOTSTRAP` is unset); clones/updates `jundot/omlx` at `~/src/jundot/omlx`, creates/updates an isolated venv at `~/.local/share/omlx/venv` (recreating automatically on Python `major.minor` mismatch), installs editable `omlx`, compiles native custom Metal kernels when Xcode's Metal toolchain (`xcrun -sdk macosx metal`) is present (warns and skips custom kernels if unavailable or `OMLX_SKIP_KERNELS=true`), and symlinks `~/.local/bin/omlx` |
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

- GPU acceleration enabled with flash attention by default (`--flash-attn on`) and `--n-gpu-layers -1` (`N_GPU_LAYERS=-1`)
- Standard quantization: `4` (default; `UD-Q4_K_XL`), `2`, `3`, `5`, `6`, `8` via `-q / --quantization` (`-q 8` maps to `Q8_0` on `high`; `-q 5` and `-q 6` are rejected on `high --family deepseek`)
- KV cache quantization: `q8_0` for `text` and `low`, `f16` for `high` and `medium` (`nvfp4` KV cache + `fp8` indexer for `medium --vllm` on Linux/CUDA)
- Universal context size: `65536` (64K tokens) by default; override with `-c <size>` or `CTX_SIZE`
- Batch/ubatch: `2048` / `2048` (`high`), `2048` / `1024` (`text`), `2048` / `512` (`medium`, `low`)
- Memory optimizations:
  - `--load-mode mmap`: memory-maps model weights efficiently (`--lazy-mode off` on `high` [`glm`] and `medium`; `--lazy-mode on` and `--override-tensor per_layer_token_embd.weight=CPU` on `high --family deepseek`)
  - `--parallel <n>` (`1` default, or `PARALLEL` env var)
  - `low --vllm` (Linux/CUDA RTX 5090): `unsloth/gemma-4-26B-A4B-it-NVFP4` (`GPU_MEMORY_UTILIZATION=0.90`, `--enable-prefix-caching`, `--disable-flashinfer-autotune`, `gemma4` tool/reasoning parsers)
  - `--fit off` (`high`, `low`, `text`)
- Observability:
  - `--metrics` (Prometheus endpoint at `/metrics`, default: disabled)
  - `--slots` (slots monitoring endpoint at `/slots`, default: disabled)
  - `-v, --verbosity <n>` (log verbosity level, default: 3)
- Purpose-specific tuning:
  - `high` (`--family glm`, default; `GLM-5.3-Flash`): `threads=24`, `temp=1.0`, `top-k=-1`, `top-p=0.95`, `min-p=0.0`, `repeat_penalty=1.0`, `batch=2048`, `ubatch=2048`, `--lazy-mode off`, `--reasoning on`, `--reasoning-effort high`, `--chat-template-kwargs '{"reasoning_effort":"high"}'`, self-contained BF16 `mmproj-BF16.gguf`, and `draft-mtp` speculative decoding enabled by default (`--spec-draft-n-max 2`)
  - `high` (`--family deepseek`, `DeepSeek-V4.1-Flash-1214`): `threads=24`, `temp=1.0`, `top-p=1.0`, `top-k=0`, `min-p=0.0`, `repeat_penalty=1.0`, `batch=2048`, `ubatch=2048`, `--load-mode mmap`, `--lazy-mode on`, `--override-tensor per_layer_token_embd.weight=CPU`, `--reasoning on`, `--chat-template-kwargs '{"reasoning_effort":75}'` (`--no-reasoning` → `'{"enable_thinking":false}'`), self-contained BF16 `mmproj-BF16.gguf`; speculative decoding is opt-in (`--speculative` → `draft-mtp`, `--spec-draft-n-max 2`)
  - `medium` (`Qwen4-35B-A3B` GGUF): `temp=1.0`, `top-k=20`, `top-p=0.95`, `min-p=0.0`, `--presence-penalty 0.0`, `--reasoning on`, `--reasoning-effort high`, `--chat-template-kwargs '{"reasoning_effort":"high"}'`; native `draft-mtp` speculative decoding (`--spec-draft-n-max 2`) and self-contained BF16 `mmproj-BF16.gguf`
  - `medium --vllm` (Linux/CUDA): `primitive-ai/Qwen4-35B-A3B-NVFP4A16` default (`GPU_MEMORY_UTILIZATION=0.50`, `--enable-prefix-caching`, NVFP4 KV cache, FP8 indexer, MTP-3, `qwen4` parsers, Rust frontend)
  - `medium --omlx` (macOS/Apple Silicon): `mlx-community/Qwen4-35B-A3B-oQ4e-mtp`, `max_context_window: 65536`, Qwen4 sampling (`temp=1.0`, `top_p=0.95`, `top_k=20`, `min_p=0.0`, `presence_penalty=0.0`, `repetition_penalty=1.0`), `mtp_enabled`, `thinking_budget_tokens: 12288`, paged SSD KV cache (`~/.omlx/cache`), `8GB` hot cache, and native custom Metal kernels when built with Xcode's Metal toolchain
  - `low` (`Gemma 4 26B-A4B`): `temp=1.0`, `top-p=0.95`, `top-k=64`, `min-p=0.0`, `cache K/V q8_0/q8_0`, `--reasoning off`, `--chat-template-kwargs '{"enable_thinking":false}'` (opt-in `--reasoning on` → `'{"enable_thinking":true}'`), self-contained BF16 `mmproj-BF16.gguf`; speculative decoding is opt-in (`--speculative` → `draft-mtp`, `--spec-draft-n-max 2`)
  - `text` (`Mistral Small 3.2 24B`): `temp=0.15`, `top-k=-1`, `top-p=1.00`, `--jinja`, `--cache-ram 8192`, speculative decoding defaults to `ngram-mod` (`--spec-ngram-mod-n-match 16 --spec-ngram-mod-n-min 4 --spec-ngram-mod-n-max 16`), or `draft-simple` when draft model is provided
  - `transcription` (`Whisper`): auto-detects `cuda` -> `mps` -> `cpu`, disables FP16 on CPU, thread-safe transcription mutex

## Troubleshooting

**Model not loading**: Verify RAM (16GB+), GPU/VRAM, model name and quantization.

**Connection failures**: Verify llama-server or whisper-server is running.

**Performance issues**: Enable flash attention, reduce context size, adjust quantization.

## What to Avoid

- Do not modify model defaults without clear reason — quantization levels and context sizes are tuned for specific hardware profiles
- Do not change port allocations without updating all dependent configurations
- Do not skip `set -e` error handling in shell scripts
