# AI Tools

Utilities for running local LLMs and audio transcription servers

## Overview

This repository provides unified scripts and configurations for hosting local AI models: `llama-server` and `vllm serve` for text and multimodal LLM inference, and a persistent Python server for OpenAI-compatible Whisper audio transcription.

All model hosting is unified behind a single entrypoint `bin/run-model` with purpose-oriented model aliases:
- **`jzaleski/text`**: Mistral-Small 3.2 24B Instruct running on port 8080 (default). High-throughput text generation and coding model with Jinja templating, flash attention, self-contained BF16 mmproj support, and speculative decoding via `draft-simple` (when draft model provided) or `ngram-mod` (when requested).
- **`jzaleski/multi`**: Qwen4-35B-A3B running on port 8080 with a self-contained BF16 multimodal projector (`<tag>.mmproj`, auto-downloaded). Vision-capable model with reasoning preservation (`--reasoning on --reasoning-effort high`), F16 KV cache, and self-contained MTP speculative decoding (`<tag>.mtp`, `draft-mtp`, auto-downloaded). With `--vllm`, `bin/run-model multi --vllm` alternatively serves `jzaleski/multi` via vLLM across both platforms:
  - **Linux/CUDA (DGX Spark GB10):** `primitive-ai/Qwen4-35B-A3B-NVFP4A16` (`GPU_MEMORY_UTILIZATION=0.60`, shared INT4 `lm_head`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` parsers, Rust frontend).
  - **macOS/Apple Silicon (`vllm-metal`):** `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint), auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja` co-located in the model dir), `--max-model-len 65536`, `GPU_MEMORY_UTILIZATION=0.60`, and `qwen3_coder`/`qwen3` parsers (currently text-only without MTP or prefix caching pending upstream `vllm-metal#1485`, while vision and MTP weights are already included on disk).
- **`jzaleski/transcription`**: Persistent OpenAI-compatible Whisper HTTP server running on port 8765 (`lib/whisper_server.py`). Supports `/v1/audio/transcriptions` (both `multipart/form-data` uploads and JSON payloads with local file paths), `/health`, and `/v1/models` with hardware-accelerated inference (`cuda` -> `mps` -> `cpu`).

Both LLMs (`text` and `multi`) support standard quantizations (`-q 2|3|4|5|6|8`, defaulting to `4`), a universal default context window (`65536` tokens, overrideable via `-c / --ctx-size` or `CTX_SIZE`; up to 131072 for `text`, and 262144+ for `multi` depending on available memory), and full unified memory optimizations (`--load-mode mlock`, `--cache-reuse 256`, `--cache-ram -1`). Bind address is controlled by the `HOST` env var (default `127.0.0.1`; set `HOST=0.0.0.0` to expose on the LAN, or `HOST=0.0.0.0,::` for dual-stack IPv4/IPv6). Listen ports default to `8080` (text/multi LLMs) and `8765` (transcription), overrideable via `PORT` or `-p / --port`.

Models are loaded from HuggingFace and quantized for efficient local inference.

## Project Structure

```
.
├── bin/                            # Main execution scripts
│   ├── bootstrap                   # System setup and configuration bootstrap
│   ├── install-dependencies        # Installs/upgrades Homebrew base packages
│   ├── configure-git               # Configures global git settings (core.excludesfile)
│   ├── configure-python            # Sets up pyenv, installs Python 3.12.16 and requirements.txt
│   ├── configure-opencode          # Installs opencode-v2 via the anomalyco/tap Homebrew tap, configures shell init
│   ├── configure-llama-dot-cpp     # Clones and builds llama.cpp with Metal/CUDA (EXTENDED_BOOTSTRAP=true)
│   ├── configure-vllm              # Installs vLLM into isolated venv ~/.local/share/vllm/venv and symlinks ~/.local/bin/vllm (Linux/CUDA & macOS Apple Silicon, EXTENDED_BOOTSTRAP=true)
│   ├── download-model              # Downloads a single GGUF file from Hugging Face via curl
│   └── run-model                   # Unified model launcher (CLI orchestrator for text, multi, transcription)
├── lib/                            # Backend runners and supporting server libraries
│   ├── run-model-llama-dot-cpp.sh  # llama-server / llama-cli backend for text and multi GGUF
│   ├── run-model-vllm.sh           # vLLM backend for multi --vllm on Linux/CUDA and macOS/Apple Silicon
│   ├── run-model-whisper.sh        # Whisper transcription backend
│   └── whisper_server.py           # Persistent OpenAI-compatible Whisper HTTP server
├── tests/                          # Test suites
│   ├── test_opencode_agents_skills.py # OpenCode V2 structural contract tests (opencode.json, 9 agents, 21 skills)
│   ├── test_opencode_wrapper.sh    # Stub-based test harness for the opencode wrapper
│   ├── test_run_model.sh           # CLI test harness for bin/run-model
│   ├── test_vllm.sh                # Offline stub-based test harness for bin/configure-vllm and bin/run-model multi --vllm
│   └── test_whisper_server.py      # Unit tests for persistent Whisper server
├── home/                           # Dotfiles and config files to symlink
│   ├── .config/opencode/           # Opencode V2 configuration, 9 agents, and 21 skills
│   │   ├── agents/
│   │   │   ├── analyst.md          # Data pipeline analyst (ingest → analyze → report)
│   │   │   ├── design.md           # UX/UI and WCAG 2.1 AA accessibility design lead
│   │   │   ├── engineer.md         # Adaptive software engineer (default)
│   │   │   ├── executive.md        # Top-level cross-functional orchestrator (mode: primary)
│   │   │   ├── marketing.md        # KPI-driven growth researcher and facilitator
│   │   │   ├── product.md          # Semi-technical product lead (triage → backlog-shaping → handoff)
│   │   │   ├── quality.md          # Quality assurance and functional regression bar-keeper
│   │   │   ├── security.md         # Black-box security and vulnerability audit lead
│   │   │   └── support.md          # Inbound support and operations triage lead
│   │   ├── skills/                 # 21 vendored self-contained skills (no external plugins)
│   │   │   ├── analyze/            # Quantitative findings + convergence/anomaly checks (analyst stage 2)
│   │   │   ├── backlog-shaping/    # Codebase-grounded backlog & ticket shaping (product)
│   │   │   ├── coder/              # Sub-agent implementer (TDD, self-review)
│   │   │   ├── debugging/          # Root cause analysis for bugs and test failures
│   │   │   ├── diagnosing-sessions/# Forensic read-only OpenCode session & loop diagnosis (meta)
│   │   │   ├── finisher/           # Verify, merge/PR, cleanup
│   │   │   ├── growth-research/    # Product-grounded market research & KPI facilitation (marketing)
│   │   │   ├── handoff/            # Package shaped work into liftable + subagent-ready briefs (product)
│   │   │   ├── ingest/             # Extract + clean + normalize raw files (analyst stage 1)
│   │   │   ├── planner/            # Task decomposition + independence analysis
│   │   │   ├── qa-verify/          # Black-box Playwright/curl/CLI verification & regression expansion (quality)
│   │   │   ├── report/             # Deliver verified findings in requested formats (analyst stage 3)
│   │   │   ├── researcher/         # Design & discovery (approval-gated)
│   │   │   ├── reviewer/           # Spec compliance + code quality review
│   │   │   ├── security-audit/     # Black-box secrets, CVE, authz & exposure audit pipeline (security)
│   │   │   ├── test-driven-development/ # Red-Green-Refactor & good test guidelines
│   │   │   ├── triage/             # Fast 10-bucket classification & peer routing front door
│   │   │   ├── ux-spec/            # Flows, 7-state UI matrix, WCAG 2.1 AA & Playwright assertions (design)
│   │   │   ├── verification-before-completion/ # Evidence-before-claims gate function
│   │   │   ├── working-document/   # Single root WORKING-DOCUMENT.md: status, content, session log (workspace repos)
│   │   │   └── writing-skills/     # TDD pressure testing & OpenCode V2 skill standards (meta)
│   │   ├── plugins/
│   │   │   └── model-curator/      # Local plugin: model allowlists, provider labels, alphabetical picker
│   │   └── opencode.json           # OpenCode V2 providers, agents, policies, experimental, plugins, MCP config
│   ├── .jzaleski/
│   │   └── init/
│   │       ├── rc3/
│   │       │   ├── cuda.bash           # Shell environment for CUDA (bin, lib, CUDA_HOME/CUDA_PATH)
│   │       │   └── cuda.zsh -> cuda.bash
│   │       ├── rc4/
│   │       │   ├── pyenv.bash          # Shell environment for pyenv (bin, shims, rehash)
│   │       │   └── pyenv.zsh -> pyenv.bash
│   │       └── rc5/
│   │           ├── opencode.bash       # Shell alias: opencode → ~/.local/lib/opencode.sh
│   │           └── opencode.zsh -> opencode.bash
│   ├── .jzaleskirc                     # Shell environment and custom init-scripts loader
│   └── .local/lib/
│       └── opencode.sh                 # Opencode wrapper script (clean sessions, config defaults, session persistence)
├── .default-python-version         # Default Python version for pyenv (3.12.16)
└── requirements.txt                # Python dependencies (huggingface_hub, openai-whisper, torch)
```

## Bootstrap System

The project includes a bootstrap system for setting up your development environment:

```bash
# Run bootstrap (will prompt before overwriting)
bin/bootstrap

# Run bootstrap non-interactively (overwrite without prompt)
ASSUME_YES=true bin/bootstrap
```

The bootstrap script:
- Initializes and updates git submodules if present (none currently)
- Copies files from `home/` to your `$HOME` directory
- Runs an explicit ordered array of scripts from `bin/`

### Bootstrap Scripts

Scripts run in the order defined in the `bin_scripts` array in `bin/bootstrap`:

| Script | Purpose |
|--------|---------|
| `bin/install-dependencies` | Installs Homebrew (if missing) and installs/upgrades: `ag`, `btop`, `cmake`, `curl`, `git`, `gitleaks`, `jq`, `htop`, `llama.cpp`, `nvtop`, `openssl`, `osv-scanner`, `readline`, `sqlite`, `wget`, `zsh` |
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

## Prerequisites

- At least 16GB RAM for 20B+ models (Apple Silicon or Linux CUDA)
- GPU support (recommended: Apple Silicon Metal / NVIDIA CUDA)
- Homebrew (macOS)
- Python 3.12 (managed via `pyenv` by `bin/configure-python`, default `3.12.16`)
- Xcode and Metal toolchain (required on Apple Silicon macOS for `vllm-metal` source builds via `bin/configure-vllm`)
- `ffmpeg` (required for Whisper audio transcription)

## Opencode Agent Configuration(s)

### Multi-Model & OpenCode V2 Tooling Adjustments

Models vary in tool-calling and interactivity behavior across Anthropic, Gemini, and local models (Qwen, DeepSeek, Gemma, Mistral). Gemini and local models in particular tend to skip tool calls or simulate execution inline unless explicitly instructed. Every agent uses native OpenCode V2 tool names (`skill` with `id:`, `subagent` with `agent:`, `shell`, `edit`) paired with `CRITICAL` literal tool-execution directives and a uniform interactivity & escalation contract (continuous execution for clear bounded goals; mandatory pause — or `Status: NEEDS_HUMAN_DECISION` in subagent mode — on ambiguous scope, breaking backwards compatibility, sizeable cross-cutting trade-offs, and irreversible/external actions).

The project includes **9** OpenCode V2 agent configurations in `home/.config/opencode/agents/`:

- **executive.md** (`mode: primary`): Top-level cross-functional orchestrator — decomposes multi-role and KPI goals flat across the 8 specialists, mediates `NEEDS_HUMAN_DECISION` escalations, and synthesizes verified outcomes (`edit: *` denied)
- **engineer.md** (`mode: all`, default): Adaptive software engineer — triages task scope, then handles trivial changes directly (Path A), dispatches parallel coders for multi-file work (Path B), or runs the full researcher → planner → coder → reviewer → finisher lifecycle for larger features (Path C; optional trigger-based parallel `security` check ahead of `reviewer`)
- **analyst.md** (`mode: all`): Data pipeline analyst (renamed from the legacy data persona; may commit its own verified scripts, reports, and data artifacts; `docs/analyst/` workspace for kept intermediate artifacts) — runs raw data through ingest → analyze → report with normalization evidence gates, distribution anomaly checks, and parallel ingest fan-out
- **product.md** (`mode: all`): Semi-technical product lead — inspects codebases read-only for real system context, manages backlogs/tickets, shapes edge-case-hardened specs (`backlog-shaping`), and packages dual-mode liftable/subagent-ready handoffs (behavioral write scope — never app code/tests/CI/manifests/migrations/secrets; `docs/product/` workspace; may commit own verified work locally)
- **quality.md** (`mode: all`): Quality assurance and functional regression bar-keeper — verifies features black-box/end-to-end via Playwright, `curl`, and API/CLI probes, expands automated regression suites, and produces reproducible bug packets without editing production app code (auth/permission boundary and security probing moved to `security`; `docs/quality/` workspace; may commit own verified tests/reports locally)
- **security.md** (`mode: all`): Black-box security and vulnerability audit lead — scans for leaked secrets (`gitleaks`) and dependency CVEs (`osv-scanner`), probes live local auth/permission, HTTP hardening, and exposure boundaries, and delivers redacted, reproducible findings packets without editing production app code or application test suites (`tests/`, `e2e/`) so it runs conflict-free in parallel with `quality` (`docs/security/` workspace; may commit own verified reports locally)
- **support.md** (`mode: all`): Inbound support and operations triage lead — answers technical/product inquiries by citing observed code/docs/logs, reproduces bug reports read-only with boundary evidence, and routes or tags in peers (behavioral write scope; `docs/support/` workspace; may commit own verified work locally)
- **marketing.md** (`mode: all`): KPI-driven marketing researcher and facilitator — grounds strategy read-only in repo docs/code, conducts domain/market research, ranks KPI hypotheses, and facilitates `product`, `design`, and `analyst` (behavioral write scope; `docs/marketing/` workspace; may commit own verified work locally)
- **design.md** (`mode: all`): UX/UI and accessibility design lead — creates user journeys, complete 7-state UI matrices, WCAG 2.1 AA accessibility specs, and Playwright-verifiable assertions (behavioral write scope; `docs/design/` workspace; may commit own verified work locally)

Agent configurations are managed via the bootstrap system and integrate with the local llama-server (llama.cpp) instance. The default agent is `engineer`.

> **See [`docs/agents-and-skills.md`](docs/agents-and-skills.md) for a comprehensive reference** describing every agent and every skill — their V2 `mode`, `permissions` guardrails, execution model (inline vs. `subagent`), hard gates, peer tag-in DAGs, and how the 9-persona organization fits together.

### Post-Bootstrap Cleanup (Migrating from Legacy Roster)

Because `bin/bootstrap` copies files from `home/` into `$HOME` without deleting retired files, machines migrating from the legacy 3-agent / 15-skill roster should run this one-time cleanup command after bootstrapping:

```bash
rm -rf ~/.config/opencode/agents/data.md ~/.config/opencode/skills/scope ~/.config/opencode/skills/refine
```

### Local Skills

Workflow skills are vendored locally under `home/.config/opencode/skills/` (**21** total, each a single self-contained `SKILL.md` — no external plugin dependencies):

**Engineering** (8 skills, orchestrated primarily by `engineer`; `debugging`, `test-driven-development`, and `verification-before-completion` are shared across specialists):

| Skill | Purpose |
|-------|---------|
| `researcher` | Design & discovery — clarifying questions, approach proposals, spec writing with user approval gate |
| `planner` | Task decomposition with exact file paths, signatures, commands, and parallel-dispatch independence analysis |
| `coder` | Sub-agent implementer — TDD, self-review, structured status reporting |
| `debugging` | Root cause analysis for bugs, test failures, or unexpected behavior (also used read-only by `quality`, `security`, and `support`) |
| `reviewer` | Dual-mode review — spec compliance (did they build what was asked?) then code quality |
| `finisher` | Verify tests, detect workspace state, present merge/PR options, execute with cleanup |
| `test-driven-development` | Red-Green-Refactor iron law and good test guidelines before writing production code (also used by `quality`) |
| `verification-before-completion` | Evidence-before-claims gate function and rationalization prevention before any completion claim (shared across all 9 agents) |

**Analyst** (3 skills, orchestrated by `analyst`):

| Skill | Purpose |
|-------|---------|
| `ingest` | Extract data from raw files (PDF, XLSX, CSV, JSON, HTML, Markdown, text), clean each, converge into one normalized dataset with evidence gates; parallelizes per-file via an escalation ladder |
| `analyze` | Single-pass quantitative findings on the clean dataset — aggregations, comparisons, trends, outliers, distributions, joins, with convergence & anomaly checks |
| `report` | Deliver verified findings in one or more formats (Markdown, CSV, XLSX, JSON, text, inline; non-interactive Markdown fallback in subagent mode) with a mandatory Artifacts & Scripts section |

**Product & Routing** (3 skills, orchestrated by `product`, `executive`, and `support`):

| Skill | Purpose |
|-------|---------|
| `triage` | Fast, single-pass, inline-only front door classifying inbound requests across 10 buckets (8 specialist lanes + `needs-info` + `not-actionable`) with loop-aware routing |
| `backlog-shaping` | Semi-technical codebase-grounded backlog review, ticket filing/transitions (MCP or `gh` CLI / `docs/scopes/`), edge-case hardening, backwards-compatibility check, and single checkable deliverables |
| `handoff` | Dual-mode execution packaging — turns shaped work into both a human-liftable `docs/handoffs/` artifact and a verbatim `subagent`-ready payload after passing a 7-item hard gate |

**QA, Security, Marketing & Design Discipline** (4 skills):

| Skill | Purpose |
|-------|---------|
| `qa-verify` | Four-stage black-box verification pipeline (`quality`): coverage & risk audit → live Playwright/`curl`/CLI probing → regression test expansion → QA evidence report & reproducible bug packets |
| `security-audit` | Four-stage black-box security pipeline (`security`): surface & tool inventory → automated secrets (`gitleaks`) & CVE (`osv-scanner`) scans → live non-destructive auth/permission, HTTP hardening & exposure probing → coverage matrix & redacted findings routing (`docs/security/`) |
| `growth-research` | Four-stage KPI & positioning pipeline (`marketing`): read-only product grounding → domain/market research & baselines → ranked KPI hypotheses → cross-functional facilitation brief (`docs/marketing/`) |
| `ux-spec` | Four-stage UX/UI design pipeline (`design`): existing UI & token audit → user journeys & flows → complete 7-state UI matrix → WCAG 2.1 AA accessibility & Playwright-verifiable assertions (`docs/design/`) |

**Meta** (2 skills, vendored & adapted for OpenCode V2):

| Skill | Purpose |
|-------|---------|
| `writing-skills` | TDD (`RED → GREEN → REFACTOR`) pressure testing via `subagent(agent: "general")`, form-to-failure matching, cross-model micro-testing, and OpenCode V2 SDO skill standards |
| `diagnosing-sessions` | Strictly read-only forensic investigation of misbehaving OpenCode sessions and multi-agent loops across 6 cited evidence dimensions (`opencode session list`, `opencode export`, `opencode.log`) |

**Workspace** (1 skill, shared by all agents; `engineer` only in non-code workspace repos; `executive` delegates the update):

| Skill | Purpose |
|-------|---------|
| `working-document` | Standardizes one root `WORKING-DOCUMENT.md` per operations/research/evidence repo — status & next steps (named owners, pending decisions, blockers) on top, working content or deliverable pointers in the middle, newest-first session log + how to resume at the bottom; read first at session start, updated before the completion claim, legacy `NEXT_SESSION.md` migrated in, marker-delimited export blocks for externally sent content (`README.md` stays the stable layout/rules file) |

## Environment Variables

You can override default settings via environment variables.

| Variable | Description | Default |
|----------|-------------|---------|
| `HOST` | Network interface address to bind the server to | `127.0.0.1` (set `0.0.0.0` for LAN, or `0.0.0.0,::` for dual-stack IPv4/IPv6) |
| `PORT` | Network port for the server to listen on | `8080` (text/multi), `8765` (transcription) |
| `MODEL` | Override model path (text/multi) or Whisper model name | derived from quantization (text/multi), `turbo` (transcription) |
| `DEVICE` | Compute device for Whisper transcription (`auto`, `mps`, `cuda`, `cpu`) | `auto` |
| `MODELS_DIR` | Directory for downloaded GGUF and Hugging Face (`--vllm`) models (`${MODELS_DIR}/<namespace>/<model-name>`) | `~/.cache/models` |
| `CTX_SIZE` | Context window size in tokens | `65536` |
| `GPU_MEMORY_UTILIZATION` | vLLM GPU memory fraction for `multi --vllm` | `0.60` |
| `VLLM_TOOL_CALL_PARSER` | Override vLLM tool-call parser for `multi --vllm` | `qwen4` (Linux/CUDA), `qwen3_coder` (macOS/Metal) |
| `VLLM_REASONING_PARSER` | Override vLLM reasoning parser for `multi --vllm` | `qwen4` (Linux/CUDA), `qwen3` (macOS/Metal) |
| `VLLM_CHAT_TEMPLATE` | Override `--chat-template` path for `multi --vllm` | built-in (Linux/CUDA), `<model-dir>/tokenizer-compat/chat_template.jinja` (macOS/Metal) |
| `N_GPU_LAYERS` | Number of layers offloaded to GPU | `-1` (all) |
| `THREADS` | Number of CPU threads to use for inference | `8` |

CLI flags (`-H/--host`, `-p/--port`, `-m/--model`, `-d/--device`) take highest precedence, followed by standard environment variables (`HOST`, `PORT`, `MODEL`, `DEVICE`) and built-in defaults.

## Components

### run-model
Unified model launcher driving `llama-server` (`lib/run-model-llama-dot-cpp.sh`) for text and multi models, `vllm serve` (`lib/run-model-vllm.sh`) for `multi --vllm` on Linux/CUDA and macOS/Apple Silicon, and `lib/whisper_server.py` (`lib/run-model-whisper.sh`) for audio transcription. Accepts an optional positional purpose argument (`text`, `multi`, `transcription`, defaulting to `text`):

```bash
bin/run-model [options] [text|multi|transcription] [-- <additional args>]
# Or with explicit flags:
bin/run-model --purpose <purpose> [options]
bin/run-model --text | --multi | --transcription [options]
```

**Purposes:**
- **`text`** (default): Mistral Small 3.2 24B Instruct running on port 8080 (alias `jzaleski/text`). High-speed, high-accuracy model with Jinja templating, flash attention, mmproj support, and speculative decoding via `ngram-mod` (or draft model when provided).
- **`multi`**: Qwen4-35B-A3B running on port 8080 (alias `jzaleski/multi`) with an F16 multimodal projector (`--mmproj`, auto-downloaded). Vision-capable model with reasoning preservation (`--reasoning on --reasoning-effort high`), F16 KV cache, and auto-downloaded MTP speculative decoding (`draft-mtp`). Pass `--vllm` to serve `jzaleski/multi` via vLLM with automatic OS-specific defaults and `0.0.0.0,::` → `::` dual-stack normalization:
  - **Linux/CUDA (DGX Spark GB10):** serves `primitive-ai/Qwen4-35B-A3B-NVFP4A16` (`--gpu-memory-utilization 0.60`, shared INT4 `lm_head`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` parsers, Rust frontend).
  - **macOS/Apple Silicon (`vllm-metal`):** serves `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint) with auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja` co-located in the model dir), `--served-model-name jzaleski/multi`, `--max-model-len 65536`, `--gpu-memory-utilization 0.60`, and `qwen3_coder`/`qwen3` parsers (overridable via `VLLM_TOOL_CALL_PARSER` / `VLLM_REASONING_PARSER`; chat template overridable via `VLLM_CHAT_TEMPLATE`).
- **`transcription`**: Persistent OpenAI-compatible Whisper HTTP server running on port 8765 (`lib/whisper_server.py`). Supports `/v1/audio/transcriptions`, `/health`, and `/v1/models` with hardware-accelerated inference (`cuda` -> `mps` -> `cpu`).

**CLI Options:**
- `-q, --quantization <2|3|4|5|6|8>`: Model quantization (default: `4`). Applies to `text` and `multi` (accepted and ignored under `--vllm`, which uses `NVFP4A16` on Linux/CUDA and `oQ4e-mtp` on macOS/Apple Silicon).
- `-H, --host <host>`: Host interface to bind (default: `127.0.0.1` or `HOST` env var; under `--vllm`, `0.0.0.0,::` or `::,0.0.0.0` normalizes to `::` for dual-stack bind).
- `-p, --port <port>`: Port to listen on (default: `8080` for text/multi, `8765` for transcription, or `PORT` env var).
- `-m, --model <path|name>`: Override model GGUF path (for `text`/`multi`), Hugging Face repo ID or local model directory (for `multi --vllm`, default `primitive-ai/Qwen4-35B-A3B-NVFP4A16` on Linux/CUDA or `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` on macOS/Apple Silicon), or Whisper model name (for `transcription`, default `turbo`).
- `-c, --ctx-size <size>`: Context window tokens (default: `65536` or `CTX_SIZE` env var; easily overridden to `131072`, `262144`, etc.).
- `-ngl, --n-gpu-layers <n>`: Number of layers offloaded to GPU (default: `-1` or `N_GPU_LAYERS`).
- `-t, --threads <n>`: CPU threads to use for inference (default: `8` or `THREADS`).
- `--temp <temp>`: Sampling temperature (default: `0.15` for text, `1.0` for multi).
- `--top-k <k>`: Top-k sampling threshold (default: `-1` for text, `20` for multi).
- `--top-p <p>`: Top-p sampling threshold (default: `1.00` for text, `0.95` for multi).
- `--min-p <p>`: Min-p sampling threshold (default: `0.0` for multi).
- `--jinja / --no-jinja`: Enable or disable Jinja templating (default: enabled).
- `-fa, --flash-attn [on|off|auto]`: Flash attention mode (default: `on`).
- `--load-mode <mmap|mlock|auto>`: Memory loading mode (default: `mmap`).
- `--speculative / --no-speculative`: Speculative decoding (default: `ngram-mod` for text, `draft-mtp` for multi).
- `--spec-type <type>`: Speculative decoding algorithm (`ngram-mod` or `draft-simple` for text, `draft-mtp` for multi).
- `-md, --draft-model <path>`: Explicit path to draft model GGUF or MTP file.
- `--draft-max <n>`: Number of draft tokens to predict (default: `2` for multi, `3` for `multi --vllm` on Linux/CUDA, `5` for draft-simple).
- `--reasoning [on|off|auto]`: Enable reasoning in chat (default: `on` for multi).
- `--reasoning-effort <low|medium|high>`: Reasoning effort (default: `high` for multi).
- `--chat-template-kwargs <json>`: Chat template kwargs JSON (default: `'{"reasoning_effort":"high"}'` for multi).
- `--metrics / --no-metrics`: Enable Prometheus metrics endpoint (default: disabled).
- `--slots / --no-slots`: Enable slots monitoring endpoint (default: disabled).
- `-v, --verbosity <n>`: Set log verbosity level (default: 3).
- `-d, --device <device>`: Inference device for Whisper transcription (`auto`, `mps`, `cuda`, `cpu`; default: `auto`).
- `--vllm`: Use the vLLM backend for `multi`, serving `jzaleski/multi` with `--max-model-len 65536`, `--gpu-memory-utilization 0.60`, `--enable-auto-tool-choice`, and `0.0.0.0,::` → `::` dual-stack normalization:
  - **Linux/CUDA (DGX Spark GB10):** serves `primitive-ai/Qwen4-35B-A3B-NVFP4A16` with shared INT4 `lm_head` (`int4_per_group_32_asym`), NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` tool/reasoning parsers, and the Rust frontend (`VLLM_USE_RUST_FRONTEND=1`).
  - **macOS/Apple Silicon (`vllm-metal`):** serves `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint) with auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja` co-located in the model dir; override via `VLLM_CHAT_TEMPLATE`) and `qwen3_coder`/`qwen3` parsers (override via `VLLM_TOOL_CALL_PARSER` / `VLLM_REASONING_PARSER`). Rejects Intel (`x86_64`) macOS.
- `--gpu-memory-utilization <fraction>`: vLLM GPU memory fraction for `multi --vllm` (default: `0.60` or `GPU_MEMORY_UTILIZATION` env var).
- `--download-only`: Download and verify the Hugging Face checkpoint for `multi --vllm` into `${MODELS_DIR}/${model}` via `hf download` (and on macOS/Apple Silicon, fetch `Qwen/Qwen4-35B-A3B`'s `tokenizer-compat/chat_template.jinja` into the default model dir before writing `.download-complete`) and exit without starting the server.
- `--cli`: Run interactive `llama-cli` instead of `llama-server` (text and multi; not supported with `--vllm`).
- `--dry-run`: Print the underlying command without executing.
- `--multi`: Run multi model (alias `jzaleski/multi`).
- `-- <args>`: Pass additional arguments directly to the backend (`llama-server`, `vllm serve`, or `whisper_server.py`).

> **DGX Spark GB10 driver note:** Qwen4 vision support under `multi --vllm` requires NVIDIA driver **R595+** (CUDA 13.2 PTX). On hosts running **R580**, pass `-- --language-model-only` via passthrough for text-only serving.
>
> **macOS Apple Silicon (`vllm-metal`) note:** Per upstream [`vllm-project/vllm-metal#1485`](https://github.com/vllm-project/vllm-metal/issues/1485), Qwen4 on `vllm-metal` is currently text-only without MTP speculative decoding or prefix caching until upstream lands them. `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` already includes the vision encoder and MTP weights on disk, so re-running `EXTENDED_BOOTSTRAP=true bin/configure-vllm` will pick up upstream support as it lands; in the meantime, `bin/run-model multi` (without `--vllm`) provides Qwen4 vision and MTP via `llama-server`.

**Model Mapping & Quantization Matrix:**

| Purpose | Quant | Model File / Split Pattern | Hugging Face Repository | Key Tuning Defaults |
|---|---|---|---|---|
| `text` (default) | `4` (default) | `Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.gguf` + `...UD-Q4_K_XL.mmproj` | `unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF` | ctx `65536`, batch `2048`, ubatch `1024`, cache K/V `q8_0`/`q8_0`, load-mode `mmap`, temp `0.15`, jinja on, flash-attn on, fit off, cache-ram `8192`, speculative auto-detect (`ngram-mod`) |
| `text` | `5` | `Mistral-Small-3.2-24B-Instruct-2506-UD-Q5_K_XL.gguf` + `...UD-Q5_K_XL.mmproj` | `unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF` | ctx `65536`, batch `2048`, ubatch `1024`, cache K/V `q8_0`/`q8_0`, load-mode `mmap`, temp `0.15`, jinja on, flash-attn on, fit off, cache-ram `8192`, speculative auto-detect (`ngram-mod`) |
| `text` | `6` | `Mistral-Small-3.2-24B-Instruct-2506-UD-Q6_K_XL.gguf` + `...UD-Q6_K_XL.mmproj` | `unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF` | ctx `65536`, batch `2048`, ubatch `1024`, cache K/V `q8_0`/`q8_0`, load-mode `mmap`, temp `0.15`, jinja on, flash-attn on, fit off, cache-ram `8192`, speculative auto-detect (`ngram-mod`) |
| `text` | `8` | `Mistral-Small-3.2-24B-Instruct-2506-UD-Q8_K_XL.gguf` + `...UD-Q8_K_XL.mmproj` | `unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF` | ctx `65536`, batch `2048`, ubatch `1024`, cache K/V `q8_0`/`q8_0`, load-mode `mmap`, temp `0.15`, jinja on, flash-attn on, fit off, cache-ram `8192`, speculative auto-detect (`ngram-mod`) |
| `multi` | `4` (default) | `UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf` (2 parts) + `<tag>.mmproj` (BF16) | `unsloth/Qwen4-35B-A3B-GGUF` | ctx `65536`, batch `2048`, ubatch `512`, cache K/V `f16`/`f16`, temp `1.0`, top-k `20`, top-p `0.95`, min-p `0.0`, flash-attn on, load-mode `mmap`, lazy-mode off, fit off, reasoning on, reasoning-effort high, speculative auto-detect (native `draft-mtp` max 2) |
| `multi` | `5` | `UD-Q5_K_XL/Qwen4-35B-A3B-UD-Q5_K_XL-00001-of-00002.gguf` (2 parts) + `<tag>.mmproj` (BF16) | `unsloth/Qwen4-35B-A3B-GGUF` | ctx `65536`, batch `2048`, ubatch `512`, cache K/V `f16`/`f16`, temp `1.0`, top-k `20`, top-p `0.95`, min-p `0.0`, flash-attn on, load-mode `mmap`, lazy-mode off, fit off, reasoning on, reasoning-effort high, speculative auto-detect (native `draft-mtp` max 2) |
| `multi` | `6` | `UD-Q6_K_XL/Qwen4-35B-A3B-UD-Q6_K_XL-00001-of-00002.gguf` (2 parts) + `<tag>.mmproj` (BF16) | `unsloth/Qwen4-35B-A3B-GGUF` | ctx `65536`, batch `2048`, ubatch `512`, cache K/V `f16`/`f16`, temp `1.0`, top-k `20`, top-p `0.95`, min-p `0.0`, flash-attn on, load-mode `mmap`, lazy-mode off, fit off, reasoning on, reasoning-effort high, speculative auto-detect (native `draft-mtp` max 2) |
| `multi` | `8` | `UD-Q8_K_XL/Qwen4-35B-A3B-UD-Q8_K_XL-00001-of-00002.gguf` (2 parts) + `<tag>.mmproj` (BF16) | `unsloth/Qwen4-35B-A3B-GGUF` | ctx `65536`, batch `2048`, ubatch `512`, cache K/V `f16`/`f16`, temp `1.0`, top-k `20`, top-p `0.95`, min-p `0.0`, flash-attn on, load-mode `mmap`, lazy-mode off, fit off, reasoning on, reasoning-effort high, speculative auto-detect (native `draft-mtp` max 2) |
| `multi --vllm` (Linux/CUDA) | NVFP4A16 | Downloaded via `hf download` to `${MODELS_DIR}/<repo>` (`.download-complete` sentinel) | `primitive-ai/Qwen4-35B-A3B-NVFP4A16` | Linux/CUDA (DGX Spark GB10): `--served-model-name jzaleski/multi`, `--max-model-len 65536`, `--gpu-memory-utilization 0.60`, shared INT4 `lm_head` (`int4_per_group_32_asym`), NVFP4 KV cache (`nvfp4`), FP8 indexer (`fp8`), MTP-3 speculative decoding, `qwen4` tool/reasoning parsers, Rust frontend (`VLLM_USE_RUST_FRONTEND=1`) |
| `multi --vllm` (macOS/Metal) | oQ4e-mtp (~35.2 GB MLX-VLM) | Downloaded via `hf download` to `${MODELS_DIR}/<repo>` + co-located `tokenizer-compat/chat_template.jinja` from `Qwen/Qwen4-35B-A3B` (`.download-complete` sentinel) | `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` | macOS/Apple Silicon (`vllm-metal`): `--served-model-name jzaleski/multi`, `--max-model-len 65536`, `--gpu-memory-utilization 0.60`, `--chat-template <dir>/tokenizer-compat/chat_template.jinja`, `qwen3_coder` / `qwen3` parsers (overridable via `VLLM_TOOL_CALL_PARSER` / `VLLM_REASONING_PARSER`, chat template via `VLLM_CHAT_TEMPLATE`), text-only without MTP/prefix caching pending `vllm-metal#1485` |
| `transcription` | N/A | Downloaded via OpenAI Whisper cache (`~/.cache/whisper`) | `openai/whisper` (default `turbo`) | auto-detect `cuda` -> `mps` -> `cpu`, disable FP16 on CPU, thread-safe inference lock |

**Model Cache Layout (`$MODELS_DIR`):**

All GGUF and Hugging Face (`--vllm`) checkpoints are stored under `${MODELS_DIR}/<namespace>/<model-name>` (default `~/.cache/models`), keeping namespaces collision-free across `unsloth/...` (`llama-server`), `primitive-ai/...` (Linux/CUDA vLLM), and `mlx-community/...` (macOS `vllm-metal`):

```
~/.cache/models/
├── unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF/...  # text (llama.cpp)
├── unsloth/Qwen4-35B-A3B-GGUF/...                        # multi (llama.cpp)
├── primitive-ai/Qwen4-35B-A3B-NVFP4A16/                  # multi --vllm (Linux/CUDA)
│   └── .download-complete
└── mlx-community/Qwen4-35B-A3B-oQ4e-mtp/                 # multi --vllm (macOS/Metal)
    ├── tokenizer-compat/chat_template.jinja              # fetched from Qwen/Qwen4-35B-A3B
    └── .download-complete
```

### whisper_server.py
A persistent Python HTTP server (`lib/whisper_server.py`) exposing an OpenAI-compatible transcription interface:
- **`POST /v1/audio/transcriptions`**: Supports both `multipart/form-data` file uploads and JSON bodies containing a local `file_path` or `path`.
- **`GET /health`**: Health check reporting server status, loaded model, active device, and MPS/CUDA availability.
- **`GET /v1/models`**: Lists available Whisper models.
- **CLI Options**: Supports `-H, --host`, `-p, --port`, `-m, --model`, `-d, --device` aligning with `run-model`.
- **Environment Configuration**: CLI flags > standard environment variables (`HOST`, `PORT`, `MODEL`, `DEVICE`) > defaults.
- **Acceleration**: Automatically selects `cuda` (if NVIDIA GPU present), `mps` (Apple Silicon Metal Performance Shaders), or `cpu`. Automatically disables FP16 precision on CPU to prevent PyTorch warnings.
- **Concurrency**: Thread-safe single-instance inference protected by a mutex lock.

## Usage

```bash
# Start text generation server (default: Mistral Small 3.2 24B, Q4, port 8080)
./bin/run-model
./bin/run-model text

# Start text generation with Q6 quantization
./bin/run-model text -q 6

# Start vision-capable model (Qwen4-35B-A3B, Q4, port 8080)
./bin/run-model multi

# Start vision-capable model with Q6 quantization
./bin/run-model multi -q 6

# Start multi model via vLLM on Linux/CUDA (Qwen4-35B-A3B NVFP4A16) or macOS/Apple Silicon (Qwen4-35B-A3B oQ4e-mtp via vllm-metal), port 8080
./bin/run-model multi --vllm

# Dual-stack LAN vLLM server on port 8081 with 256K context (matches opencode.json local-multi)
HOST="0.0.0.0,::" ./bin/run-model multi --vllm -p 8081 -c 262144

# Pre-download and verify the platform's vLLM Hugging Face checkpoint (and chat template on macOS) without starting the server
./bin/run-model multi --vllm --download-only

# Text-only passthrough on DGX Spark hosts running NVIDIA driver R580 (vision requires R595+)
./bin/run-model multi --vllm -- --language-model-only

# Start persistent Whisper transcription server (port 8765)
./bin/run-model transcription

# Expose on the LAN
HOST=0.0.0.0 ./bin/run-model text

# Override context size or port
./bin/run-model text -c 131072 -p 8888

# Launch interactive CLI instead of HTTP server
./bin/run-model --cli text
./bin/run-model --cli multi -q 6

# Dry run to inspect the exact underlying command
./bin/run-model text -q 6 --dry-run
```

### Client API Examples

**Text completions (`jzaleski/text` on port 8080):**
```bash
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "jzaleski/text",
    "messages": [{"role": "user", "content": "Explain unified memory in Apple Silicon."}]
  }'
```

**Multimodal completions (`jzaleski/multi` on port 8080):**
```bash
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "jzaleski/multi",
    "messages": [
      {
        "role": "user",
        "content": [
          {"type": "text", "text": "Describe this architecture diagram."},
          {"type": "image_url", "image_url": {"url": "data:image/png;base64,..."}}
        ]
      }
    ]
  }'
```

**Audio transcription via file upload (port 8765):**
```bash
curl http://localhost:8765/v1/audio/transcriptions \
  -F "file=@/path/to/recording.mp3" \
  -F "model=turbo"
```

**Audio transcription via local file path (port 8765):**
```bash
curl http://localhost:8765/v1/audio/transcriptions \
  -H "Content-Type: application/json" \
  -d '{"file_path": "/path/to/recording.mp3"}'
```

**Transcription health check:**
```bash
curl http://localhost:8765/health
```

## Architecture

All model execution is consolidated under `bin/run-model`, which delegates to modular backend runners under `lib/`: `lib/run-model-llama-dot-cpp.sh` (`llama-server` / `llama-cli`), `lib/run-model-vllm.sh` (`vllm serve` on Linux/CUDA and macOS/Apple Silicon), and `lib/run-model-whisper.sh` (`lib/whisper_server.py`):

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

With `--vllm`, `bin/run-model multi --vllm` dispatches to `lib/run-model-vllm.sh` and launches `vllm serve` under the same `jzaleski/multi` alias (`--max-model-len 65536`, `--gpu-memory-utilization 0.60`, `HOST="0.0.0.0,::"` normalized to `--host ::`):
- **Linux/CUDA (DGX Spark GB10):** serves `primitive-ai/Qwen4-35B-A3B-NVFP4A16` (shared INT4 `lm_head`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` parsers, Rust frontend).
- **macOS/Apple Silicon (`vllm-metal`):** serves `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint) with auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja`) and `qwen3_coder`/`qwen3` parsers (text-only without MTP or prefix caching pending upstream `vllm-metal#1485`, while vision and MTP weights are already present on disk).

All GGUF and Hugging Face checkpoints share `${MODELS_DIR}/<namespace>/<model-name>` (default `~/.cache/models`) without namespace collisions across `unsloth/...`, `primitive-ai/...`, and `mlx-community/...`. `HOST` defaults to `127.0.0.1` across all launchers; set `HOST=0.0.0.0` to expose on the LAN (or `HOST=0.0.0.0,::` for dual-stack IPv4/IPv6 — automatically normalized to `::` under `--vllm`). Listen ports default to `8080` (text and multi LLMs) and `8765` (transcription); override with `PORT` or `-p / --port` when running servers concurrently.

## Opencode Agent Architecture

The OpenCode V2 setup provides a 9-persona agentic organization: one top-level `executive` orchestrator (`mode: primary`) plus 8 peer specialists (`mode: all`) that work both as direct entrypoints and as peer subagents inside a bounded DAG:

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

### Provider Configuration

The OpenCode V2 configuration (`home/.config/opencode/opencode.json`) defines two local OpenAI-compatible `providers`:
- **`local-multi`** (`http://server-hostname-or-ip:8081/v1`) → **`jzaleski/multi`**: Qwen4-35B-A3B with F16 multimodal projector. Universal 65,536 token context (57,344 input, 8,192 output). Text and image input capabilities (`tools: true`).
- **`local-text`** (`http://server-hostname-or-ip:8082/v1`) → **`jzaleski/text`**: Mistral-Small 3.2 24B Instruct. Universal 65,536 token context (57,344 input, 8,192 output). Text-only input capability (`tools: true`).

Each provider's `settings.baseURL` ships templated with the `server-hostname-or-ip` placeholder rather than a hardcoded `localhost` — replace it with `localhost` if opencode runs on the same machine as the model server, or with that machine's actual hostname/IP if opencode runs elsewhere. The `HOST` env var independently governs whether the underlying server binds to `127.0.0.1` (local-only) or `0.0.0.0` (LAN-reachable).

| Provider | Endpoint | Model | Context | Input | Output | Capabilities |
|----------|----------|-------|---------|-------|--------|--------------|
| `local-multi` | `server-hostname-or-ip:8081` | `jzaleski/multi` | 65,536 | 57,344 | 8,192 | text+image in, text out, tools |
| `local-text` | `server-hostname-or-ip:8082` | `jzaleski/text` | 65,536 | 57,344 | 8,192 | text in, text out, tools |

### Agent Roles

| Agent | V2 Mode | Capabilities | Permissions & Output Style |
|-------|---------|--------------|----------------------------|
| `executive` | `primary` | Top-level cross-functional / KPI orchestrator — decomposes multi-role goals flat across specialists, mediates `NEEDS_HUMAN_DECISION` gates, runs `triage`, `diagnosing-sessions`, and `verification-before-completion` | Denies `edit: *` and `subagent: executive`; delegates all mutations and synthesizes verified outcomes |
| `engineer` | `all` (default) | Adaptive scope triage — direct edits (Path A), parallel `coder` dispatch (Path B), or full `researcher` → `planner` → `coder` → `reviewer` ×2 → `finisher` lifecycle (Path C); skill authoring via `writing-skills` | Open `edit`, denies `subagent: executive` / `engineer`; Path A/B working tree (Path A may commit when safe); Path C feature branch + commits/PR |
| `analyst` | `all` | Staged data pipeline — parallel `ingest` (evidence-gated normalization) → single-pass `analyze` (reconciliation & anomaly checks) → verified `report` | Open `edit` (hard constraint: read-only raw inputs & app code), denies `subagent: executive` / `analyst`; may commit own verified scripts/reports/artifacts; `docs/analyst/` workspace; requested format or Markdown fallback in subagent mode |
| `product` | `all` | Semi-technical product lead — codebase-grounded `triage` → `backlog-shaping` (edge cases, backwards-compatibility check, single checkable tickets via MCP/`gh`/`docs/scopes/`) → dual-mode `handoff` | No `edit` rules (behavioral scope: never app code/tests/CI/manifests/migrations/secrets; `docs/product/` workspace; may commit own verified work locally), denies `subagent: executive` / `product`; inline triage + `docs/scopes/` + liftable & `subagent`-ready `docs/handoffs/` |
| `quality` | `all` | Outside-in functional quality & regression bar-keeper — `qa-verify` (coverage audit → live Playwright/`curl`/CLI probing → automated regression expansion → QA evidence report), `debugging`, `test-driven-development` (auth/permission boundary and security probing live in `security`) | Open `edit` for tests/reports (hard constraint: never edits production app code; `docs/quality/` workspace; may commit own verified tests/reports locally), denies `subagent: executive` / `quality`; pass/fail matrices, regression tests, reproducible bug packets |
| `security` | `all` | Black-box security & vulnerability audit lead — `security-audit` (surface & tool inventory → `gitleaks` secrets & `osv-scanner` CVE scans → live local auth/permission, HTTP hardening & exposure probing → coverage matrix & redacted findings routing), read-only `debugging` | No `edit` rules (behavioral scope: reports only — never app code, `tests/`, CI, manifests/lockfiles, migrations, or `.env*` so it runs conflict-free in parallel with `quality`; `docs/security/` workspace; may commit own verified reports locally), denies `subagent: executive` / `security`; coverage matrices & redacted findings packets |
| `support` | `all` | Inbound support & operations triage — `triage`, cited codebase/doc/log answers, read-only `debugging` reproductions, and evidence-backed peer routing | No `edit` rules (behavioral scope; `docs/support/` workspace; may commit own verified work locally), denies `subagent: executive` / `support`; cited inline answers, reproducible bug packets, optional runbooks under `docs/support/` |
| `marketing` | `all` | KPI-driven researcher & facilitator — `growth-research` (read-only product grounding → web/market research & `analyst` baselines → ranked KPI hypotheses → facilitation brief) | No `edit` rules (behavioral scope; `docs/marketing/` workspace; may commit own verified work locally), denies `subagent: executive` / `marketing`; briefs under `docs/marketing/` + scoped asks for `product`, `design`, `analyst` |
| `design` | `all` | UX/UI, interaction architecture & accessibility lead — `ux-spec` (existing UI/token audit → user journeys → complete 7-state UI matrix → WCAG 2.1 AA & Playwright-verifiable assertions) | No `edit` rules (behavioral scope; `docs/design/` workspace; may commit own verified work locally), denies `subagent: executive` / `design`; buildable UX specs under `docs/design/` for `engineer` and `quality` |

### Disabled Built-in Agents

The built-in `build` and `plan` agents that ship with OpenCode are disabled in `opencode.json` (`agents.build.disabled: true`, `agents.plan.disabled: true`) — only the 9 custom agents above are active.

### Plugins

No external plugin dependencies. All 21 workflow skills are vendored locally under `home/.config/opencode/skills/`, and the only enabled plugin is the local `./plugins/model-curator` plugin inside this repository. If any third-party project disappears tomorrow, the agents and skills continue working identically.

### MCP Integrations

The following MCP integrations are configured under `mcp.servers` in `opencode.json` and **disabled by default** (`"disabled": true`):

| Integration | Type | Command / URL | Notes |
|-------------|------|---------------|-------|
| AWS API | local | `uvx mcp-proxy-for-aws@latest https://aws-mcp.YOUR_AWS_REGION.api.aws/mcp --metadata AWS_REGION=YOUR_AWS_REGION --profile YOUR_AWS_PROFILE` | Set `"disabled": false` in `opencode.json` to use; requires `uvx` (uv) |
| Chrome DevTools | local | `npx -y chrome-devtools-mcp@latest` | Set `"disabled": false` in `opencode.json` to use; requires Node.js/npm on `PATH` (not installed by the bootstrap system) |
| Figma | remote | `https://mcp.figma.com/mcp` | Set `"disabled": false` in `opencode.json` to use; authenticate via OAuth on first use |
| Google Cloud | local | `npx -y @google-cloud/gcloud-mcp` | Set `"disabled": false` in `opencode.json` to use; requires Node.js/npm on `PATH` (not installed by the bootstrap system) |
| GitHub | remote | `https://api.githubcopilot.com/mcp/` | Set `"disabled": false` in `opencode.json` to use; requires a Personal Access Token in headers |
| Jira | remote | `https://mcp.atlassian.com/v2/mcp` | Set `"disabled": false` in `opencode.json` to use |
| Playwright | local | `npx @playwright/mcp@latest --browser chromium` | Set `"disabled": false` in `opencode.json` to use; requires Node.js/npm on `PATH` (not installed by the bootstrap system) |
| Sentry | remote | `https://mcp.sentry.dev/mcp` | Set `"disabled": false` in `opencode.json` to use; authenticate via OAuth on first use |
| Vercel | remote | `https://mcp.vercel.com/v1/mcp` | Set `"disabled": false` in `opencode.json` to use |

### Usage

```bash
# Run opencode with default agent (engineer)
opencode --prompt "your question or task"

# Orchestrate a cross-functional initiative from the top-level executive agent
opencode --agent executive --prompt "audit checkout friction, improve conversion, and verify E2E"

# Invoke any of the 8 peer specialists directly
opencode --agent engineer --prompt "implement this feature"
opencode --agent analyst --prompt "ingest and analyze these CSV/PDF files"
opencode --agent product --prompt "review open issues and shape the next sprint ticket"
opencode --agent quality --prompt "run Playwright and curl verification and expand regression coverage"
opencode --agent security --prompt "audit this repo for secrets, dependency CVEs, and auth/exposure issues"
opencode --agent support --prompt "investigate why webhook retries are failing in this repo"
opencode --agent marketing --prompt "research competitive positioning and propose KPI hypotheses"
opencode --agent design --prompt "specify UX flows, all UI states, and WCAG 2.1 AA requirements"

# Non-interactive
opencode run --agent engineer "explain this repository"
```

### Opencode Wrapper Script

The project includes `home/.local/lib/opencode.sh`, a wrapper script for the OpenCode 2.x CLI that starts every session clean, applies per-repo model/agent defaults, runs each session with a private server, and persists sessions so they can be resumed. It is aliased to the `opencode` command via `home/.jzaleski/init/rc5/opencode.bash`, which is sourced via `home/.jzaleskirc` by the bootstrap system.

```bash
# Via alias after bootstrap
opencode [options] [directory]

# Direct invocation
~/.local/lib/opencode.sh [options] [directory]
```

**Features:**
- Always runs with a private server (`--standalone`) so concurrent sessions across projects stay isolated; skipped when `--standalone` or `--server` is passed explicitly
- Starts every session clean: clears recent models, favorite models, and saved variant selections in OpenCode's `model.json` (other keys preserved)
- Reads default model/agent values from layered `.opencode-config` files and passes them to OpenCode via `OPENCODE_CONFIG_CONTENT` (the 2.x TUI has no `--model`/`--agent` flags)
- Still accepts `--model`/`-m` and `--agent` on the TUI, translating them into config content
- Persists the last top-level session ID to `.last-opencode-session` in the git repo root after each TUI run (looked up via `opencode session list`)
- Resumes via `--continue`/`-c` by reading the persisted session ID (works even after moving the repo); falls back to OpenCode's native `--continue` when no ID is persisted
- Sets default CLI settings via `OPENCODE_CLI_CONFIG_CONTENT` (tabs mode `auto` by default: `{"tabs":{"mode":"auto"}}`), while merging any pre-existing `OPENCODE_CLI_CONFIG_CONTENT` overrides
- Propagates OpenCode's exit code

**Subcommand handling:**

| Invocation | Behavior |
|------------|----------|
| `opencode [options] [directory]` (TUI) | All features above |
| `opencode run ...` / `opencode mini ...` | Private server, clean model state, `.opencode-config` defaults; their native `--model`/`--agent` flags still take precedence |
| Any other subcommand (`service`, `auth`, `upgrade`, ...) | Passed through to `opencode` untouched |

**Default Model/Agent Configuration**

Commit a `.opencode-config` JSON file to a repo root (or a subdirectory) to set per-repo defaults, or place one at `~/.opencode-config` in your home directory to set global user defaults:

```json
{
  "model": "jzaleski/text",
  "agent": "engineer"
}
```

- Both keys are optional — set either, both, or neither. `model` maps to OpenCode's `model` and `agent` to `default_agent`.
- Files are layered, closest wins: `~/.opencode-config` → repo-root `.opencode-config` → current-directory (or `[directory]` argument) `.opencode-config`.
- Precedence (lowest to highest): `opencode.json` → `.opencode-config` files → a pre-existing `OPENCODE_CONFIG_CONTENT` → CLI `--model`/`-m`/`--agent`.
- Invalid JSON prints a warning to stderr and that file is ignored — the underlying `opencode` command still runs.
- Unlike `.last-opencode-session`, repo-root `.opencode-config` is meant to be committed to the repo.

**Required binaries** (all installed via bootstrap): `jq`, `opencode`; `git` is optional (used to locate the repo root)

**Environment Variables:**
- `RESET_OPENCODE_HISTORY` — Clear recent models, favorites, and variant selections on each invocation (default: `true`)
- `RESET_OPENCODE_TABS` — On a fresh TUI launch, drop the current directory's saved tabs; not applied when resuming with `--continue`/`-c` or `--session`/`-s` (default: `true`)

### Configuration Notes

- `update`: `"disable"` (manual updates only)
- `default_agent`: `"engineer"` (full tool access for general work; switch to `executive` or any specialist via `--agent`, `.opencode-config`, or the TUI switcher)
- `policies`: denies `provider.use` for `huggingface`, `opencode`, `openai`, and `vllm`
- `agents`: built-in `build` and `plan` agents are disabled (`disabled: true`)
- `experimental.subagent_depth`: `3` (supports flat `executive` orchestration and bounded peer tag-in DAGs while per-agent V2 `permissions` mechanically block upward and self recursion)
- `providers`: `local-multi` (`http://server-hostname-or-ip:8081/v1`) and `local-text` (`http://server-hostname-or-ip:8082/v1`) ship with a `server-hostname-or-ip` placeholder in `settings.baseURL` — replace with `localhost` or the actual hostname/IP
- Universal context window set to 65,536 tokens (57,344 input, 8,192 output)

### Model Curator Plugin

`home/.config/opencode/plugins/model-curator/` is a local OpenCode plugin that curates the model picker. It is enabled in `opencode.json` under `plugins`:

```json
{
  "package": "./plugins/model-curator",
  "options": {
    "allowlists": { "google-vertex": ["gemini-3.8-flash", "gemini-4-carbon"] },
    "labels": { "google-vertex": "Vertex AI", "jzaleski": "Local" },
    "alphabetize": true,
    "stripRegion": true
  }
}
```

- `allowlists` — per-provider model IDs to keep; providers without an entry keep all models
- `labels` — per-provider suffix added to display names, e.g. `Gemini 4 Carbon [Vertex AI]`, `jzaleski/multi [Local]`
- `alphabetize` — order the picker by display name instead of newest-first (default: `true`)
- `stripRegion` — remove a trailing region marker such as `(Global)` or `(US)` from display names, e.g. for Bedrock cross-region inference profiles (default: `false`). Allowlisting two regions of the same model then yields identical names
- Models defined in `opencode.json` must **not** set `name` if they should be labeled: OpenCode re-applies a configured `name` after plugin transforms, so it always wins. Omit `name` (the model ID is shown) or write the label into the name yourself, as `jzaleski/text` does

## Performance Tips

- GPU acceleration enabled with flash attention by default (`--flash-attn on`)
- Standard quantization: `4` (default), `5`, `6`, `8` via `-q / --quantization`
- KV cache quantization: `q8_0` for text, `f16` for multi
- Universal context size: `65536` (64K tokens) by default; override with `-c <size>` or `CTX_SIZE` (up to 131072 for `text`, 262144+ for `multi`)
- Batch/ubatch: `2048` / `1024` for text, `2048` / `512` for multi
- Memory optimizations:
  - `--load-mode mlock`: pins model weights in RAM to prevent macOS memory compression latency and swapping
  - `--cache-reuse 256`: reuses KV cache for shared prompt prefixes across turns
  - `--cache-ram -1`: removes the default 8GiB slot RAM cache cap for memory-rich systems
  - `--parallel 1`
  - `--metrics`
- Purpose-specific tuning:
  - `text` (Mistral Small 3.2 24B): `temp=0.15`, `top-k=-1`, `top-p=1.00`, `--jinja`, self-contained BF16 mmproj; speculative decoding defaults to native autoregressive; uses `ngram-mod` when explicitly requested (`--spec-ngram-mod-n-match 16 --spec-ngram-mod-n-min 4 --spec-ngram-mod-n-max 16`), or `draft-simple` when draft model is provided
  - `multi` (Qwen4-35B-A3B): `temp=1.0`, `top-k=20`, `top-p=0.95`, `min-p=0.0`, `--image-min-tokens 1024`, `--reasoning on`, `--reasoning-effort high`, `--reasoning-preserve`, `--chat-template-kwargs '{"reasoning_effort":"high"}'`; auto-downloads and uses `draft-mtp` speculative decoding (`--spec-draft-n-max 2`, `<tag>.mtp`) and self-contained BF16 mmproj (`<tag>.mmproj`)
  - `transcription` (Whisper): auto-detects `cuda` -> `mps` -> `cpu`, disables FP16 on CPU, thread-safe transcription mutex

## Troubleshooting

**Bootstrap issues:**
- Run with `ASSUME_YES=true` for non-interactive mode
- If using an existing Python version manager (such as `asdf`), set `USE_EXISTING_PYTHON_MANAGER=true`

**Model not loading:**
- Ensure you have enough RAM (16GB+ recommended)
- Verify model name and quantization level

**Slow inference:**
- Enable flash attention (`--flash-attn on`)
- Reduce context size (`-c 32768`)
- Use Q4 quantization (`-q 4`)

**Quality issues:**
- Sampling defaults are tuned specifically for coding and agentic reasoning: `temp=0.15` for text, `temp=1.0` for multi
- For more creative responses, increase `temp` (e.g. `0.7`) and `top-p`
- For deterministic output, use lower temperatures

**Memory issues:**
- Reduce `CTX_SIZE` for smaller context windows
- Use lower quantization (`-q 4`)
