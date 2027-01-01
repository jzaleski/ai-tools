# AI Tools

Utilities for running local LLMs and audio transcription servers

## Overview

This repository provides unified scripts and configurations for hosting local AI models: `llama-server`, `vllm serve`, and `omlx serve` for text and multimodal LLM inference, a persistent Python server for OpenAI-compatible Whisper audio transcription, and a live endpoint smoke/capability validator (`bin/test-model`).

All model hosting is unified behind a single entrypoint `bin/run-model` backed by modular per-tier Bash profiles under `lib/models/`:
- **`jzaleski/high`** (`high`): Flagship multimodal reasoning tier for Mac Studio (M3 Ultra) running on port 8080 (default), selectable via `--family <glm|deepseek>` (or `FAMILY`):
  - **`--family glm` (default):** GLM-5.3-Flash 320B-A18B (`unsloth/GLM-5.3-Flash-GGUF`) with 6-shard Q4 default (`UD-Q4_K_XL`, up to 8-shard `Q8_0`), required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), F16 KV cache, `24` threads / `2048` ubatch, `--lazy-mode off`, `reasoning_effort` preservation (`high` default), and native MTP speculative decoding enabled by default (`draft-mtp`, max `2`).
  - **`--family deepseek`:** DeepSeek-V4.1-Flash-1214 (`unsloth/DeepSeek-V4.1-Flash-1214-GGUF`, MoE + Engram conditional memory) with 9-shard Q4 default (`UD-Q4_K_XL`, up to 9-shard mainline-compatible `Q8_0`; `-q 5` and `-q 6` rejected), required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), F16 KV cache, `--load-mode mmap` + `--lazy-mode on` + `--override-tensor per_layer_token_embd.weight=CPU` for Engram SSD streaming, `{"reasoning_effort":75}` default (`--no-reasoning` → `{"enable_thinking":false}`), and opt-in speculative decoding (`--speculative` → `draft-mtp`).
- **`jzaleski/medium`** (`medium`): Qwen4-35B-A3B (`unsloth/Qwen4-35B-A3B-GGUF`) running on port 8080 with a 2-part GGUF split, required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), F16 KV cache, `reasoning_effort` preservation (`high` default), and `draft-mtp` speculative decoding. Also supports `--vllm` (cross-platform) and `--omlx` (Apple Silicon):
  - **Linux/CUDA (`--vllm`, DGX Spark GB10):** official `Qwen/Qwen4-35B-A3B-FP8` default (`GPU_MEMORY_UTILIZATION=0.75`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` parsers, Rust frontend). Explicit `-m primitive-ai/Qwen4-35B-A3B-NVFP4A16` automatically applies its shared INT4 `lm_head` `--quantization-config`, while custom `-m` repos omit checkpoint-specific overrides.
  - **macOS/Apple Silicon (`--vllm`, `vllm-metal`):** `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint), auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja` co-located in the model dir), `--max-model-len 65536`, `GPU_MEMORY_UTILIZATION=0.50`, and `qwen3_coder`/`qwen3` parsers (currently text-only without MTP or prefix caching pending upstream `vllm-metal#1485`, while vision and MTP weights are already included on disk).
  - **macOS/Apple Silicon (`--omlx`, `jundot/omlx`):** serves the same `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` weights (shared under `${MODELS_DIR}` and staged via symlink in `~/.omlx/run-model-dir`) on `HOST:8080` with `model_alias: "jzaleski/medium"`, `max_context_window: 65536`, Qwen4 sampling defaults, `mtp_enabled` speculative decoding, `thinking_budget_tokens` (`12288` loop guard), paged SSD KV cache (`~/.omlx/cache`), and `8GB` hot cache.
- **`jzaleski/low`** (`low`): Gemma 4 26B-A4B (`unsloth/gemma-4-26B-A4B-it-GGUF`) running on port 8080. Fast low-latency multimodal tier (32 GB RTX 5090 / Mac Studio) with single-file Q4 default (`gemma-4-26B-A4B-it-UD-Q4_K_XL.gguf`), required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), `q8_0` KV cache, thinking disabled by default (`--reasoning off`, `--chat-template-kwargs '{"enable_thinking":false}'`), and opt-in `--reasoning on` (`'{"enable_thinking":true}'`) and `--speculative` (`draft-mtp`).
- **`jzaleski/text`** (`text`, default): Mistral-Small 3.2 24B Instruct (`unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF`) running on port 8080 (default). High-throughput text generation and coding model with Jinja templating, flash attention, `q8_0` KV cache, `--cache-ram 8192`, optional local `.mmproj` support, and speculative decoding via `draft-simple` (when draft model provided) or `ngram-mod`.
- **`jzaleski/transcription`** (`transcription`): Persistent OpenAI-compatible Whisper HTTP server running on port 8765 (`lib/whisper_server.py`). Supports `/v1/audio/transcriptions` (both `multipart/form-data` uploads and JSON payloads with local file paths), `/health`, and `/v1/models` with hardware-accelerated inference (`cuda` -> `mps` -> `cpu`).

All LLM tiers (`high`, `medium` GGUF, `low`, `text`) support standard quantizations (`-q 2|3|4|5|6|8`, defaulting to `4`; `high --family deepseek` supports `2|3|4|8` and rejects `5|6`), a universal default context window (`65536` tokens, overrideable via `-c / --ctx-size` or `CTX_SIZE`), and `--load-mode mmap` / `--parallel 1` memory settings. Bind address is controlled by the `HOST` env var (default `127.0.0.1`; set `HOST=0.0.0.0` to expose on the LAN, or `HOST=0.0.0.0,::` for dual-stack IPv4/IPv6). Listen ports default to `8080` (LLMs) and `8765` (transcription), overrideable via `PORT` or `-p / --port`. All server launchers and clients (`opencode`, `curl`, `bin/test-model`) operate keylessly on both loopback and LAN binds (under `--omlx`, non-loopback binds configure `auth.allow_unauthenticated_inference: true` in `~/.omlx/settings.json` with an ephemeral server key when needed so `/v1/*` inference remains keyless).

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
│   ├── configure-omlx              # Builds jundot/omlx from source into ~/.local/share/omlx/venv with Metal kernels and symlinks ~/.local/bin/omlx (macOS Apple Silicon, EXTENDED_BOOTSTRAP=true)
│   ├── configure-vllm              # Installs vLLM into isolated venv ~/.local/share/vllm/venv and symlinks ~/.local/bin/vllm (Linux/CUDA & macOS Apple Silicon, EXTENDED_BOOTSTRAP=true)
│   ├── download-model              # Downloads a single GGUF/mmproj file from Hugging Face via curl
│   ├── run-model                   # Unified model launcher (CLI orchestrator for high, medium, low, text, transcription)
│   └── test-model                  # Stdlib-only live endpoint smoke and capability validator
├── lib/                            # Model profiles, backend runners, and supporting server libraries
│   ├── models/                     # Per-tier/purpose declarative Bash profiles
│   │   ├── high.sh                 # jzaleski/high (GLM-5.3-Flash 320B-A18B & DeepSeek-V4.1-Flash-1214)
│   │   ├── medium.sh               # jzaleski/medium (Qwen4-35B-A3B: llama.cpp + vLLM Linux/Darwin + oMLX Darwin arm64)
│   │   ├── low.sh                  # jzaleski/low (Gemma 4 26B-A4B)
│   │   ├── text.sh                 # jzaleski/text (Mistral-Small 3.2 24B Instruct)
│   │   └── transcription.sh        # jzaleski/transcription (Whisper Turbo)
│   ├── run-model-llama-dot-cpp.sh  # llama-server / llama-cli & --download-only backend for high, medium, low, text
│   ├── run-model-omlx.sh           # oMLX backend for medium --omlx on macOS/Apple Silicon
│   ├── run-model-vllm.sh           # vLLM backend for medium --vllm on Linux/CUDA and macOS/Apple Silicon
│   ├── run-model-whisper.sh        # Whisper transcription backend
│   └── whisper_server.py           # Persistent OpenAI-compatible Whisper HTTP server
├── tests/                          # Test suites
│   ├── test_model_smoke.py         # Offline mock-server unit tests for bin/test-model
│   ├── test_omlx.sh                # Offline stub-based test harness for bin/configure-omlx and bin/run-model medium --omlx
│   ├── test_opencode_agents_skills.py # OpenCode V2 structural contract tests (opencode.json, 9 agents, 21 skills)
│   ├── test_opencode_wrapper.sh    # Stub-based test harness for the opencode wrapper
│   ├── test_run_model.sh           # CLI test harness for bin/run-model and lib/models/*.sh
│   ├── test_vllm.sh                # Offline stub-based test harness for bin/configure-vllm and bin/run-model medium --vllm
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
| `bin/install-dependencies` | Installs Homebrew (if missing) and installs/upgrades base packages: `ag`, `btop`, `cmake`, `curl`, `git`, `gitleaks`, `jq`, `htop`, `nvtop`, `openssl`, `osv-scanner`, `readline`, `sqlite`, `wget`, `zsh` (all 3 LLM engines — `llama.cpp`, `vllm`, `omlx` — are gated behind `EXTENDED_BOOTSTRAP=true`) |
| `bin/configure-git` | Configures global git settings — sets `core.excludesfile` to `~/.gitignore` if not already set |
| `bin/configure-python` | Sets up `pyenv` at `~/.pyenv`, installs Python version from `.default-python-version` (`3.12.16`), and installs pip packages from `requirements.txt` (`huggingface_hub`, `openai-whisper`, `torch`); appends `.jzaleskirc` sourcing to `~/.bashrc` and `~/.zshrc` |
| `bin/configure-opencode` | Adds the `anomalyco/tap` Homebrew tap (if not already tapped) and trusts and installs/upgrades `anomalyco/tap/opencode-v2`; disables the shared background service (`opencode service set disabled true`) so CLI sessions run with private servers; pre-dismisses the TUI's "Getting started" sidebar card; appends `.jzaleskirc` sourcing to `~/.bashrc` and `~/.zshrc` |
| `bin/configure-llama-dot-cpp` | Sources and configures `~/.jzaleski/init/rc3/cuda.bash` in `~/.bashrc` and `~/.zshrc` via `.jzaleskirc` when CUDA is present; clones and compiles upstream `llama.cpp` locally (Metal on Apple Silicon, CUDA on NVIDIA) and installs symlinks for `llama-server` and `llama-cli` in `~/.local/bin/` (guarded by `EXTENDED_BOOTSTRAP=true`) |
| `bin/configure-omlx` | Guarded by `EXTENDED_BOOTSTRAP=true` and Apple Silicon macOS (`Darwin` + `arm64`; clean no-op with exit `0` and zero side effects on Linux, Intel macOS, or when `EXTENDED_BOOTSTRAP` is unset); clones/updates `jundot/omlx` at `~/src/jundot/omlx`, creates/updates an isolated venv at `~/.local/share/omlx/venv` (recreating automatically on Python `major.minor` mismatch), installs editable `omlx`, compiles native custom Metal kernels when Xcode's Metal toolchain (`xcrun -sdk macosx metal`) is present (warns clearly and skips custom kernels when unavailable or `OMLX_SKIP_KERNELS=true`), and symlinks `~/.local/bin/omlx` |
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
- Xcode and Metal toolchain (required on Apple Silicon macOS for `vllm-metal` source builds via `bin/configure-vllm`, and used by `bin/configure-omlx` to compile native custom Metal kernels for `omlx`)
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
| `FAMILY` | Model family selector for supported tiers (`high`: `glm` or `deepseek`; rejected elsewhere) | `glm` (`high`), unset elsewhere |
| `HOST` | Network interface address to bind the server to | `127.0.0.1` (set `0.0.0.0` for LAN, or `0.0.0.0,::` for dual-stack IPv4/IPv6) |
| `PORT` | Network port for the server to listen on | `8080` (`high`/`medium`/`low`/`text`), `8765` (`transcription`) |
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
| `N_GPU_LAYERS` | Number of layers offloaded to GPU | `-1` (all) |
| `THREADS` | Number of CPU threads to use for inference | `24` (`high`), `8` (others) |
| `PARALLEL` | Parallel decoding slots (`llama-server --parallel`) | `1` |
| `FIT` | Auto-fit unset model args to device memory (`llama-server --fit`) | `off` (`high`/`low`/`text`), unset (`medium`) |
| `TEST_MODEL_URL` | Default base URL override for `bin/test-model` | `http://127.0.0.1:8080/v1` (LLMs), `http://127.0.0.1:8765` (`transcription`) |
| `TEST_MODEL_<TIER>_URL` | Per-tier URL override for `bin/test-model --all` (`HIGH`, `MEDIUM`, `LOW`, `TEXT`, `TRANSCRIPTION`) | unset (falls back to `TEST_MODEL_URL` / default) |

CLI flags (`-H/--host`, `-p/--port`, `-m/--model`, `-d/--device`, `-g/--gpus`) take highest precedence, followed by standard environment variables (`HOST`, `PORT`, `MODEL`, `DEVICE`, `GPUS`) and built-in defaults.

## Components

### run-model
Unified model launcher sourcing per-tier/purpose profiles from `lib/models/{high,medium,low,text,transcription}.sh` and dispatching to `llama-server` / `llama-cli` (`lib/run-model-llama-dot-cpp.sh`), `vllm serve` (`lib/run-model-vllm.sh` for `medium --vllm`), `omlx serve` (`lib/run-model-omlx.sh` for `medium --omlx`), and `lib/whisper_server.py` (`lib/run-model-whisper.sh`). Accepts an optional positional purpose argument (`high`, `medium`, `low`, `text`, `transcription`, defaulting to `text`):

```bash
bin/run-model [options] [high|medium|low|text|transcription] [-- <additional args>]
# Or with explicit flags:
bin/run-model --purpose <purpose> [options]
bin/run-model --high | --medium | --low | --text | --transcription [options]
```

**Purposes:**
- **`high`**: Flagship multimodal reasoning tier (alias `jzaleski/high`, port 8080; target: Mac Studio M3 Ultra), selectable via `--family <glm|deepseek>` (or `FAMILY`):
  - **`--family glm` (default):** GLM-5.3-Flash 320B-A18B (`unsloth/GLM-5.3-Flash-GGUF`). Multi-part GGUF (`UD-Q4_K_XL` default with 6 shards; `Q8_0` with 8 shards) + required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), F16 KV cache, `24` threads / `2048` ubatch, `--lazy-mode off`, `reasoning_effort` preservation (`high` default), and native MTP speculative decoding (`draft-mtp`, max `2`, enabled by default).
  - **`--family deepseek`:** DeepSeek-V4.1-Flash-1214 (`unsloth/DeepSeek-V4.1-Flash-1214-GGUF`, MoE + Engram conditional memory). Multi-part GGUF (`-q 2`: 7 parts `UD-Q2_K_XL`, `-q 3`: 8 parts `UD-Q3_K_XL`, `-q 4`: 9 parts `UD-Q4_K_XL` default, `-q 8`: 9 parts mainline-compatible `Q8_0`; `-q 5` and `-q 6` rejected) + required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), F16 KV cache, `24` threads / `2048` ubatch, `--load-mode mmap`, `--lazy-mode on`, `--override-tensor per_layer_token_embd.weight=CPU`, `temp=1.0`, `top-p=1.0`, `top-k=0`, `min-p=0.0`, `{"reasoning_effort":75}` default (`--no-reasoning` → `{"enable_thinking":false}`), and opt-in speculative decoding (`--speculative` → `draft-mtp`, max `2`).
- **`medium`**: Qwen4-35B-A3B (`unsloth/Qwen4-35B-A3B-GGUF`, alias `jzaleski/medium`, port 8080) with a 2-part GGUF split, required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), F16 KV cache, `reasoning_effort` preservation (`high` default), and `draft-mtp` speculative decoding (`--spec-draft-n-max 2`, optional external `MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf`). Also supports `--vllm` (cross-platform) and `--omlx` (Apple Silicon `arm64`):
  - **Linux/CUDA (`--vllm`, DGX Spark GB10):** defaults to `primitive-ai/Qwen4-35B-A3B-NVFP4A16` (`--gpu-memory-utilization 0.50`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` parsers, Rust frontend, `--quantization-config '{"targets":{"*lm_head":{"weight":"int4_per_group_32_asym"}}}'`). Explicit `-m Qwen/Qwen4-35B-A3B-FP8` runs official FP8 without the `lm_head` override; custom `-m` repos omit NVFP4/FP8/MTP overrides.
  - **macOS/Apple Silicon (`--vllm`, `vllm-metal`):** serves `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint) with auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja` co-located in the model dir), `--served-model-name jzaleski/medium`, `--max-model-len 65536`, `--gpu-memory-utilization 0.50`, and `qwen3_coder`/`qwen3` parsers (overridable via `VLLM_TOOL_CALL_PARSER` / `VLLM_REASONING_PARSER`; chat template overridable via `VLLM_CHAT_TEMPLATE`).
  - **macOS/Apple Silicon (`--omlx`, `jundot/omlx`):** serves the same `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` checkpoint (sharing `${MODELS_DIR}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp` with `--vllm` and staging a symlink in `~/.omlx/run-model-dir` so oMLX never scans unrelated GGUFs or user-managed `~/.omlx/models`). Atomically updates `~/.omlx/model_settings.json` (`version: 4`, preserving other models and backing up only on change) with `model_alias: "jzaleski/medium"`, `max_context_window: 65536`, Qwen4 sampling defaults, `mtp_enabled`, `thinking_budget_tokens` (`12288` loop guard), and `chat_template_kwargs: {"reasoning_effort": "high"}`, and launches `omlx serve` with paged SSD KV cache (`~/.omlx/cache`), `8GB` hot cache, and `--headless` (admin UI off by default; pass `--admin` or `OMLX_ADMIN=true` to enable `/admin` and `/admin/chat`) on `HOST:8080`.
- **`low`**: Gemma 4 26B-A4B (`unsloth/gemma-4-26B-A4B-it-GGUF`, alias `jzaleski/low`, port 8080). Target: 32 GB RTX 5090 / Mac Studio. Under `llama.cpp`, uses single-file GGUF (`gemma-4-26B-A4B-it-UD-Q4_K_XL.gguf` default) + required BF16 multimodal projector (`mmproj-BF16.gguf`, auto-downloaded), `q8_0` KV cache, thinking disabled by default (`--reasoning off`, `--chat-template-kwargs '{"enable_thinking":false}'`), and opt-in `--reasoning on` (`'{"enable_thinking":true}'`) and `--speculative` (`draft-mtp`, optional `MTP/mtp-gemma-4-26B-A4B-it-Q8_0.gguf`). Also supports `--vllm` on Linux/CUDA (`unsloth/gemma-4-26B-A4B-it-NVFP4`, `--gpu-memory-utilization 0.90`, `--enable-prefix-caching`, `--disable-flashinfer-autotune`, `gemma4` tool/reasoning parsers) for high-concurrency continuous batching on 32 GB RTX 5090.
- **`text`** (default): Mistral Small 3.2 24B Instruct (`unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF`, alias `jzaleski/text`, port 8080). High-speed, high-accuracy text model with Jinja templating, flash attention, `q8_0` KV cache, `--cache-ram 8192`, optional local `.mmproj` support, and speculative decoding via `ngram-mod` (or `draft-simple` when draft model provided).
- **`transcription`**: Persistent OpenAI-compatible Whisper HTTP server running on port 8765 (`lib/whisper_server.py`, alias `jzaleski/transcription`). Supports `/v1/audio/transcriptions`, `/health`, and `/v1/models` with hardware-accelerated inference (`cuda` -> `mps` -> `cpu`).

**CLI Options:**
- `--family <name>`: Model family for supported tiers (`high`: `glm` [default], `deepseek`; or `FAMILY` env var; rejected on tiers without multiple families).
- `-q, --quantization <2|3|4|5|6|8>`: Model quantization (default: `4`). Applies to `high`, `medium`, `low`, and `text` under `llama.cpp` (note: `-q 8` maps to `Q8_0` on `high`; `-q 5` and `-q 6` are rejected on `high --family deepseek` because they do not exist in the repo; accepted and ignored under `medium --vllm`, which uses `FP8`/`NVFP4A16` on Linux/CUDA and `oQ4e-mtp` on macOS/Apple Silicon).
- `-H, --host <host>`: Host interface to bind (default: `127.0.0.1` or `HOST` env var; under `--vllm`, `0.0.0.0,::` or `::,0.0.0.0` normalizes to `::` for dual-stack bind).
- `-p, --port <port>`: Port to listen on (default: `8080` for `high`/`medium`/`low`/`text`, `8765` for `transcription`, or `PORT` env var).
- `-m, --model <path|name>`: Override model GGUF path (for `high`/`medium`/`low`/`text`), Hugging Face repo ID or local model directory (for `medium --vllm` and `medium --omlx`, default `Qwen/Qwen4-35B-A3B-FP8` on Linux/CUDA `--vllm` or `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` on macOS/Apple Silicon), or Whisper model name (for `transcription`, default `turbo`).
- `-c, --ctx-size <size>`: Context window tokens (default: `65536` or `CTX_SIZE` env var; easily overridden to `131072`, `262144`, etc.).
- `-ngl, --n-gpu-layers <n>`: Number of layers offloaded to GPU (default: `-1` or `N_GPU_LAYERS`).
- `-t, --threads <n>`: CPU threads to use for inference (default: `24` for `high`, `8` otherwise, or `THREADS`).
- `--parallel <n>`: Number of parallel decoding slots for `llama-server` (default: `1` or `PARALLEL` env var).
- `--workers <n>`: Number of concurrent model worker instances for `transcription` (`whisper_server.py`; default: `1` or `WHISPER_WORKERS` env var).
- `--temp <temp>`: Sampling temperature (defaults: `0.15` for `text`, `1.0` for `high`/`medium`/`low`).
- `--top-k <k>`: Top-k sampling threshold (defaults: `-1` for `text`/`high --family glm`, `0` for `high --family deepseek`, `20` for `medium`, `64` for `low`).
- `--top-p <p>`: Top-p sampling threshold (defaults: `1.00` for `text`, `1.0` for `high --family deepseek`, `0.95` for `high --family glm`/`medium`/`low`).
- `--min-p <p>`: Min-p sampling threshold (default: `0.0`).
- `--jinja / --no-jinja`: Enable or disable Jinja templating (default: enabled).
- `-fa, --flash-attn [on|off|auto]`: Flash attention mode (default: `on`).
- `--fit [on|off]` / `--no-fit`: Auto-fit unset model arguments to device memory (default: `off` on `high`, `low`, and `text`; unset on `medium`; or `FIT` env var).
- `--load-mode <mmap|mlock|auto>`: Memory loading mode (default: `mmap`).
- `--speculative / --no-speculative`: Speculative decoding (default: enabled as `ngram-mod` for `text` and `draft-mtp` for `high --family glm` and `medium`; opt-in via `--speculative` for `high --family deepseek` and `low`).
- `--spec-type <type>`: Speculative decoding algorithm (`ngram-mod` or `draft-simple` for `text`, `draft-mtp` for `high`/`medium`/`low`).
- `-md, --draft-model <path>`: Explicit path to draft model GGUF or MTP file.
- `--draft-max <n>`: Number of draft tokens to predict (defaults: `2` for `high`/`medium`/`low` GGUF, `3` for `medium --vllm` on Linux/CUDA, `5` for `text`).
- `--reasoning [on|off|auto]`: Enable/configure reasoning in chat (defaults: `on` for `high`/`medium`, `off` for `low`).
- `--reasoning-effort <level>`: Reasoning effort (default: `high` for `high --family glm`/`medium`; `high --family deepseek` omits `--reasoning-effort` by default and uses `'{"reasoning_effort":75}'` in chat template kwargs).
- `--chat-template-kwargs <json>`: Chat template kwargs JSON (auto-derived per tier unless explicitly supplied: `'{"reasoning_effort":"high"}'` for `high --family glm`/`medium`, `'{"reasoning_effort":75}'` or `'{"enable_thinking":false}'` on `--no-reasoning` for `high --family deepseek`, `'{"enable_thinking":false}'` or `'{"enable_thinking":true}'` for `low`).
- `--override-tensor <spec>` / `--no-override-tensor`: Override tensor buffer placement (default: `per_layer_token_embd.weight=CPU` for `high --family deepseek`, unset elsewhere; or `OVERRIDE_TENSOR` env var). Use `--no-override-tensor` to disable the profile default.
- `--metrics / --no-metrics`: Enable Prometheus metrics endpoint (default: disabled).
- `--slots / --no-slots`: Enable slots monitoring endpoint (default: disabled).
- `--webui / --no-webui`: Enable or disable `llama-server`'s built-in Llama Chat web UI (default: disabled / `--no-webui`, or `LLAMA_WEBUI=true`).
- `-v, --verbosity <n>`: Set log verbosity level (default: 3).
- `-d, --device <device>`: Inference device for Whisper transcription (`auto`, `mps`, `cuda`, `cpu`; default: `auto`).
- `-g, --gpus <spec[,spec...]>`: Comma-separated GPUs to use for `llama.cpp` or CUDA `transcription` (indices, case-insensitive name substrings, or GPU UUIDs; or `GPUS` env var). Resolved via `nvidia-smi` to `CUDA_VISIBLE_DEVICES` in the specified order so only those GPUs are visible and the first becomes device 0 (primary GPU). For `transcription`, applies when `--device` is `cuda` (including `cuda:<n>`) or `auto` (explicit `--gpus` with `cpu`/`mps` is rejected, while `GPUS` env var is ignored on `cpu`/`mps`); when `--workers > 1` with multiple visible CUDA GPUs on `--device cuda`/`auto`, workers distribute round-robin across `cuda:0..N-1`. Passing `all` leaves `CUDA_VISIBLE_DEVICES` untouched. Exits 1 on empty items, duplicates, ambiguous or unknown specs, missing `nvidia-smi`, or a pre-set conflicting `CUDA_VISIBLE_DEVICES`.
- `--llama-cpp` (alias `--llama.cpp`): Explicitly select the `llama.cpp` backend (`llama-server` / `llama-cli`; default for `high`, `medium`, `low`, `text`; rejects `transcription`, `--vllm`, and `--omlx`).
- `--vllm`: Use the vLLM backend for `medium` (`jzaleski/medium`) or `low` (`jzaleski/low`, Linux/CUDA only), serving `--max-model-len 65536`, `--enable-auto-tool-choice`, and `0.0.0.0,::` → `::` dual-stack normalization:
  - **Linux/CUDA (`medium --vllm`, DGX Spark GB10):** defaults to `primitive-ai/Qwen4-35B-A3B-NVFP4A16` with `--gpu-memory-utilization 0.50`, `--enable-prefix-caching`, `--disable-flashinfer-autotune`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` tool/reasoning parsers, Rust frontend (`VLLM_USE_RUST_FRONTEND=1`), and shared INT4 `lm_head` `--quantization-config`. Explicit `-m Qwen/Qwen4-35B-A3B-FP8` selects official FP8.
  - **Linux/CUDA (`low --vllm`, RTX 5090):** serves `unsloth/gemma-4-26B-A4B-it-NVFP4` with `--gpu-memory-utilization 0.90`, `--enable-prefix-caching`, `--disable-flashinfer-autotune`, and `gemma4` tool/reasoning parsers (rejects macOS/Darwin).
  - **macOS/Apple Silicon (`vllm-metal`):** serves `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint) with `--gpu-memory-utilization 0.50`, auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja` co-located in the model dir; override via `VLLM_CHAT_TEMPLATE`), and `qwen3_coder`/`qwen3` parsers (override via `VLLM_TOOL_CALL_PARSER` / `VLLM_REASONING_PARSER`). Rejects Intel (`x86_64`) macOS.
- `--gpu-memory-utilization <fraction>`: vLLM GPU memory fraction (default: `0.50` for `medium --vllm` on Linux & macOS, `0.90` for `low --vllm` on Linux/CUDA, or `GPU_MEMORY_UTILIZATION` env var).
- `--omlx`: Serve `medium` (`jzaleski/medium`) via `omlx serve` on Apple Silicon macOS (`Darwin` + `arm64`; rejects Linux, Intel macOS, `--vllm`, and `--cli`). Defaults to `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` shared under `${MODELS_DIR}` and staged via symlink in `${OMLX_MODEL_DIR}` (`~/.omlx/run-model-dir`), with `model_settings.json` (`version: 4`, `model_alias: "jzaleski/medium"`, `max_context_window: 65536`, Qwen4 sampling, `mtp_enabled`, `thinking_budget_tokens: 12288`) written atomically before launch. Loopback binds run with no API key; non-loopback binds (`0.0.0.0`, `::`, `0.0.0.0,::`, etc., including `--host`/`-H` passthrough flags) automatically set `auth.allow_unauthenticated_inference: true` in `~/.omlx/settings.json` and supply an ephemeral server key when needed so `/v1/*` inference clients remain keyless.
- `--thinking-budget <n>`: Thinking-budget loop guard tokens (`thinking_budget_tokens`) for `medium --omlx` (default: `12288` or `THINKING_BUDGET`; `0` or `--no-reasoning` disables).
- `--hot-cache-max-size <size>`: oMLX hot cache max size for `medium --omlx` (default: `8GB` or `OMLX_HOT_CACHE_MAX_SIZE`).
- `--paged-ssd-cache-dir <dir>`: oMLX paged SSD KV cache directory for `medium --omlx` (default: `~/.omlx/cache` or `OMLX_CACHE_DIR`).
- `--no-cache`: Disable oMLX paged SSD KV cache (`OMLX_NO_CACHE=true`).
- `--admin` / `--no-admin`: Enable or disable the oMLX web admin and chat UI (`/admin` and `/admin/chat`; off / `--headless` by default, or `OMLX_ADMIN=true`). Note that oMLX serves nothing at `/` (`404`); its chat UI lives at `/admin/chat`.
- `--download-only`: Download and verify model artifacts without starting the server (supports `--dry-run`; rejects custom local `-m` paths with exit 1):
  - **For `llama.cpp` profiles (`high`, `medium`, `low`, `text`):** downloads all GGUF shards (`1..num_parts`), required `mmproj-BF16.gguf`, and requested draft/MTP file via `bin/download-model`.
  - **For `medium --vllm` and `medium --omlx`:** downloads the Hugging Face checkpoint into `${MODELS_DIR}/${model}` via `hf download` and writes `.download-complete` (on macOS/Apple Silicon `--vllm`, also fetches `Qwen/Qwen4-35B-A3B`'s `tokenizer-compat/chat_template.jinja` into the default model dir).
- `--cli`: Run interactive `llama-cli` instead of `llama-server` (`high`, `medium`, `low`, `text`; not supported with `--vllm`, `--omlx`, or `transcription`).
- `--dry-run`: Print the underlying command without executing.
- `--high`, `--medium`, `--low`, `--text`, `--transcription`: Shorthand purpose flags.
- `-- <args>`: Pass additional arguments directly to the backend (`llama-server`, `vllm serve`, `omlx serve`, or `whisper_server.py`).

> **DGX Spark GB10 driver note:** Qwen4 vision support under `medium --vllm` requires NVIDIA driver **R595+** (CUDA 13.2 PTX). On hosts running **R580**, pass `-- --language-model-only` via passthrough for text-only serving.
>
> **macOS Apple Silicon (`vllm-metal` & `--omlx`) note:** Per upstream [`vllm-project/vllm-metal#1485`](https://github.com/vllm-project/vllm-metal/issues/1485), Qwen4 on `vllm-metal` is currently text-only without MTP speculative decoding or prefix caching until upstream lands them. `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` already includes the vision encoder and MTP weights on disk, so re-running `EXTENDED_BOOTSTRAP=true bin/configure-vllm` will pick up upstream support as it lands; in the meantime, both `bin/run-model medium` (via `llama-server`) and `bin/run-model medium --omlx` (via `omlx serve`, sharing the exact same `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` download directory) provide Qwen4 vision and MTP on macOS.

**Model Mapping & Quantization Matrix:**

| Purpose | Quant | Model File / Split Pattern | Hugging Face Repository | Key Tuning Defaults |
|---|---|---|---|---|
| `high` (`--family glm`, default) | `4` (default; `2`/`3`: 4 parts, `4`/`5`: 6 parts, `6`: 7 parts, `8`: `Q8_0` 8 parts) | `UD-Q4_K_XL/GLM-5.3-Flash-UD-Q4_K_XL-00001-of-00006.gguf` (6 parts) + `<tag>.mmproj` (`mmproj-BF16.gguf`) | `unsloth/GLM-5.3-Flash-GGUF` | ctx `65536`, threads `24`, batch `2048`, ubatch `2048`, cache K/V `f16`/`f16`, temp `1.0`, top-k `-1`, top-p `0.95`, min-p `0.0`, flash-attn on, load-mode `mmap`, lazy-mode off, fit off, reasoning on (`reasoning_effort: high`), speculative on (`draft-mtp` max 2) |
| `high` (`--family deepseek`) | `4` (default; `2`: 7 parts, `3`: 8 parts, `4`: 9 parts, `8`: `Q8_0` 9 parts; `5`/`6` rejected) | `UD-Q4_K_XL/DeepSeek-V4.1-Flash-1214-UD-Q4_K_XL-00001-of-00009.gguf` (9 parts) + `<tag>.mmproj` (`mmproj-BF16.gguf`) | `unsloth/DeepSeek-V4.1-Flash-1214-GGUF` | ctx `65536`, threads `24`, batch `2048`, ubatch `2048`, cache K/V `f16`/`f16`, temp `1.0`, top-k `0`, top-p `1.0`, min-p `0.0`, repeat-penalty `1.0`, flash-attn on, load-mode `mmap`, lazy-mode on, fit off, override-tensor `per_layer_token_embd.weight=CPU`, reasoning on (`{"reasoning_effort":75}`; `--no-reasoning` → `{"enable_thinking":false}`), speculative opt-in (`--speculative` → `draft-mtp` max 2) |
| `medium` | `4` (default; `2`/`3`/`4`/`5`/`6`/`8`) | `UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf` (2 parts) + `<tag>.mmproj` (`mmproj-BF16.gguf`) | `unsloth/Qwen4-35B-A3B-GGUF` | ctx `65536`, batch `2048`, ubatch `512`, cache K/V `f16`/`f16`, temp `1.0`, top-k `20`, top-p `0.95`, min-p `0.0`, presence-penalty `0.0`, flash-attn on, load-mode `mmap`, lazy-mode off, reasoning on (`reasoning_effort: high`), speculative on (`draft-mtp` max 2) |
| `medium --vllm` (Linux/CUDA) | `FP8` (default; optional `-m primitive-ai/Qwen4-35B-A3B-NVFP4A16`) | Downloaded via `hf download` to `${MODELS_DIR}/<repo>` (`.download-complete` sentinel) | `Qwen/Qwen4-35B-A3B-FP8` | Linux/CUDA (DGX Spark GB10): `--served-model-name jzaleski/medium`, `--max-model-len 65536`, `--gpu-memory-utilization 0.75`, `--enable-prefix-caching`, NVFP4 KV cache (`nvfp4`), FP8 indexer (`fp8`), MTP-3 speculative decoding, `qwen4` tool/reasoning parsers, Rust frontend (`VLLM_USE_RUST_FRONTEND=1`); `-m primitive-ai/Qwen4-35B-A3B-NVFP4A16` adds shared INT4 `lm_head` `--quantization-config` |
| `medium --vllm` (macOS/Metal) | oQ4e-mtp (~35.2 GB MLX-VLM) | Downloaded via `hf download` to `${MODELS_DIR}/<repo>` + co-located `tokenizer-compat/chat_template.jinja` from `Qwen/Qwen4-35B-A3B` (`.download-complete` sentinel) | `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` | macOS/Apple Silicon (`vllm-metal`): `--served-model-name jzaleski/medium`, `--max-model-len 65536`, `--gpu-memory-utilization 0.50`, `--chat-template <dir>/tokenizer-compat/chat_template.jinja`, `qwen3_coder` / `qwen3` parsers (overridable via `VLLM_TOOL_CALL_PARSER` / `VLLM_REASONING_PARSER`, chat template via `VLLM_CHAT_TEMPLATE`), text-only without MTP/prefix caching pending `vllm-metal#1485` |
| `medium --omlx` (macOS/Metal) | oQ4e-mtp (~35.2 GB MLX-VLM) | Shared `${MODELS_DIR}/<repo>` (`.download-complete` sentinel), staged via symlink in `~/.omlx/run-model-dir` + `~/.omlx/model_settings.json` (`version: 4`) | `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` | macOS/Apple Silicon (`omlx serve`): `model_alias: "jzaleski/medium"`, `max_context_window: 65536`, temp `1.0`, top-p `0.95`, top-k `20`, min-p `0.0`, presence-penalty `0.0`, repeat-penalty `1.0`, `mtp_enabled`, `thinking_budget_tokens: 12288`, `chat_template_kwargs: {"reasoning_effort":"high"}`, paged SSD KV cache (`~/.omlx/cache`), `8GB` hot cache |
| `low` | `4` (default; `2`/`3`/`4`/`5`/`6`/`8`) | `gemma-4-26B-A4B-it-UD-Q4_K_XL.gguf` (1 part) + `<tag>.mmproj` (`mmproj-BF16.gguf`) | `unsloth/gemma-4-26B-A4B-it-GGUF` | ctx `65536`, batch `2048`, ubatch `512`, cache K/V `q8_0`/`q8_0`, temp `1.0`, top-k `64`, top-p `0.95`, min-p `0.0`, flash-attn on, load-mode `mmap`, fit off, reasoning off (`{"enable_thinking":false}`; `--reasoning on` sets `true`), speculative opt-in (`--speculative` → `draft-mtp` max 2) |
| `text` (default) | `4` (default; `2`/`3`/`4`/`5`/`6`/`8`) | `UD-Q4_K_XL/Mistral-Small-3.2-24B-Instruct-2506-UD-Q4_K_XL.gguf` (1 part) | `unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF` | ctx `65536`, batch `2048`, ubatch `1024`, cache K/V `q8_0`/`q8_0`, load-mode `mmap`, temp `0.15`, top-k `-1`, top-p `1.00`, jinja on, flash-attn on, fit off, cache-ram `8192`, speculative auto-detect (`ngram-mod` or `draft-simple`) |
| `transcription` | N/A | Downloaded via OpenAI Whisper cache (`~/.cache/whisper`) | `openai/whisper` (default `turbo`) | auto-detect `cuda` -> `mps` -> `cpu`, disable FP16 on CPU, thread-safe inference lock |

**Model Cache Layout (`$MODELS_DIR`):**

All GGUF and Hugging Face (`--vllm` and `--omlx`) checkpoints are stored under `${MODELS_DIR}/<namespace>/<model-name>` (default `~/.cache/models`), keeping namespaces collision-free across `unsloth/...` (`llama-server`), `Qwen/...` and `primitive-ai/...` (Linux/CUDA vLLM), and `mlx-community/...` (shared between macOS `vllm-metal` and `omlx`):

```
~/.cache/models/
├── unsloth/GLM-5.3-Flash-GGUF/...                        # high --family glm (llama.cpp)
├── unsloth/DeepSeek-V4.1-Flash-1214-GGUF/...             # high --family deepseek (llama.cpp)
├── unsloth/Qwen4-35B-A3B-GGUF/...                        # medium (llama.cpp)
├── unsloth/gemma-4-26B-A4B-it-GGUF/...                   # low (llama.cpp)
├── unsloth/Mistral-Small-3.2-24B-Instruct-2506-GGUF/...  # text (llama.cpp)
├── Qwen/Qwen4-35B-A3B-FP8/                               # medium --vllm default (Linux/CUDA)
│   └── .download-complete
├── primitive-ai/Qwen4-35B-A3B-NVFP4A16/                  # medium --vllm explicit -m (Linux/CUDA)
│   └── .download-complete
└── mlx-community/Qwen4-35B-A3B-oQ4e-mtp/                 # shared by medium --vllm and medium --omlx (macOS/Metal)
    ├── tokenizer-compat/chat_template.jinja              # fetched from Qwen/Qwen4-35B-A3B (--vllm)
    └── .download-complete
```

Under `--omlx`, `lib/run-model-omlx.sh` stages a symlink to the active model inside `~/.omlx/run-model-dir/<model-id>` (cleaning stale symlinks in that directory without scanning `~/.cache/models` or touching `~/.omlx/models`), updates `~/.omlx/model_settings.json`, and stores paged SSD KV cache blocks under `~/.omlx/cache`. Loopback binds launch `omlx serve` with no API key; non-loopback binds (`HOST=0.0.0.0`, `0.0.0.0,::`, etc.) automatically set `auth.allow_unauthenticated_inference: true` in `~/.omlx/settings.json` and supply an ephemeral server key when needed so inference clients (`opencode`, `curl`, `bin/test-model`) stay completely keyless.

### whisper_server.py
A persistent Python HTTP server (`lib/whisper_server.py`) exposing an OpenAI-compatible transcription interface:
- **`POST /v1/audio/transcriptions`**: Supports both `multipart/form-data` file uploads and JSON bodies containing a local `file_path` or `path`.
- **`GET /health`**: Health check reporting server status, loaded model, active device, and MPS/CUDA availability.
- **`GET /v1/models`**: Lists available Whisper models.
- **CLI Options**: Supports `-H, --host`, `-p, --port`, `-m, --model`, `-d, --device`, and `--workers` aligning with `run-model`.
- **Environment Configuration**: CLI flags > standard environment variables (`HOST`, `PORT`, `MODEL`, `DEVICE`, `WHISPER_WORKERS`) > defaults.
- **Acceleration**: Automatically selects `cuda` (if NVIDIA GPU present), `mps` (Apple Silicon Metal Performance Shaders), or `cpu`. Automatically disables FP16 precision on CPU to prevent PyTorch warnings.
- **Concurrency**: Single-instance mutex (`--workers 1` default) or thread-safe worker pool of `--workers N` concurrent Whisper model instances (`--workers > 1`) for parallel batch transcription.

### test-model
A Python 3 standard-library-only live endpoint smoke and capability validator (`bin/test-model`) with zero external dependencies:
- **Targets**: `high`, `medium`, `low`, `text`, `transcription`, or `--all` (all 5 targets).
- **URL Overrides**: `--url` (or `TEST_MODEL_URL`), plus per-tier flags for multi-host/multi-port setups (`--high-url`, `--medium-url`, `--low-url`, `--text-url`, `--transcription-url` / `TEST_MODEL_<TIER>_URL`).
- **Options**: `--model` (override expected model ID), `--text-only` (skips single-image and multi-image checks on text-only deployments such as `medium --vllm` on macOS or NVIDIA R580), `--concurrency <n>` (default `4`), `--context-tokens <n>` (default `4096`), `--timeout <s>` (default `120`), `--json` (machine-readable summary).
- **LLM Validation Matrix (10 checks)**: `GET /v1/models` discovery, non-streaming chat completion, streaming SSE (`[DONE]` + delta chunks), single-image vision (in-memory PNG), multi-image vision (two distinct PNGs), structured JSON output (`response_format: {"type": "json_object"}`), tool calling + `role: "tool"` continuation, multi-turn state retention, context-window prompt check, and concurrent completions (`ThreadPoolExecutor`).
- **Transcription Validation Matrix (3 checks)**: `GET /health`, `GET /v1/models`, and `POST /v1/audio/transcriptions` using an in-memory silent WAV upload.

## Usage

```bash
# Start text generation server (default: Mistral Small 3.2 24B, Q4, port 8080)
./bin/run-model
./bin/run-model text

# Start high-tier flagship model (GLM-5.3-Flash 320B-A18B [default] or DeepSeek-V4.1-Flash-1214, Q4, port 8080)
./bin/run-model high
./bin/run-model high --family deepseek
./bin/run-model high --family deepseek -q 8 -c 131072

# Start low-tier fast multimodal model (Gemma 4 26B-A4B, Q4, port 8080)
./bin/run-model low
./bin/run-model low --reasoning on --speculative

# Start medium-tier multimodal model (Qwen4-35B-A3B, Q4, port 8080)
./bin/run-model medium
./bin/run-model medium -q 6

# Start medium tier via vLLM on Linux/CUDA (Qwen4-35B-A3B-NVFP4A16, 0.50 GPU util) or macOS/Apple Silicon (oQ4e-mtp, 0.50)
./bin/run-model medium --vllm

# Start medium tier via oMLX on Apple Silicon (oQ4e-mtp, MTP, paged SSD KV cache, 12288 thinking budget)
./bin/run-model medium --omlx
./bin/run-model medium --omlx --thinking-budget 8192 --hot-cache-max-size 30%
./bin/run-model medium --omlx --no-cache

# Dual-stack LAN vLLM / oMLX server (keyless for clients; --omlx sets allow_unauthenticated_inference: true automatically)
HOST="0.0.0.0,::" ./bin/run-model medium --vllm -p 8081 -c 262144
HOST="0.0.0.0,::" ./bin/run-model medium --omlx

# Explicit NVFP4A16 checkpoint on Linux/CUDA vLLM (adds shared INT4 lm_head quantization config)
./bin/run-model medium --vllm -m primitive-ai/Qwen4-35B-A3B-NVFP4A16

# Pre-download GGUF shards + mmproj via llama.cpp (or HF checkpoint via --vllm / --omlx) without starting the server
./bin/run-model high --download-only
./bin/run-model high --family deepseek --download-only
./bin/run-model medium --vllm --download-only
./bin/run-model medium --omlx --download-only

# Side-by-side coexistence / comparison on macOS Apple Silicon across all three medium backends:
#   Terminal 1 (llama.cpp GGUF on 8080):  ./bin/run-model medium -p 8080
#   Terminal 2 (vLLM Metal on 8081):      ./bin/run-model medium --vllm -p 8081
#   Terminal 3 (oMLX on 8082):            ./bin/run-model medium --omlx -p 8082
./bin/test-model medium --url http://127.0.0.1:8080/v1
./bin/test-model medium --url http://127.0.0.1:8081/v1 --text-only
./bin/test-model medium --url http://127.0.0.1:8082/v1

# Text-only passthrough on DGX Spark hosts running NVIDIA driver R580 (vision requires R595+)
./bin/run-model medium --vllm -- --language-model-only

# Start persistent Whisper transcription server (port 8765)
./bin/run-model transcription

# Expose on the LAN (keyless across all backends)
HOST=0.0.0.0 ./bin/run-model text

# Override context size or port
./bin/run-model text -c 131072 -p 8888

# Launch interactive CLI instead of HTTP server
./bin/run-model --cli text
./bin/run-model --cli medium -q 6

# Dry run to inspect the exact underlying command
./bin/run-model high --download-only --dry-run
./bin/run-model text -q 6 --dry-run

# Validate a live running endpoint (or all tiers across hosts/ports)
./bin/test-model medium --url http://127.0.0.1:8080/v1
./bin/test-model medium --url http://127.0.0.1:8080/v1 --text-only
./bin/test-model --all --high-url http://studio:8080/v1 --medium-url http://spark:8080/v1 --low-url http://gpu:8080/v1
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

**Multimodal completions (`jzaleski/high`, `jzaleski/medium`, or `jzaleski/low` on port 8080):**
```bash
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "jzaleski/medium",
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

## Testing

Run the offline test suites (all unit/stub-based, no model downloads or running servers required):

```bash
bash tests/test_run_model.sh              # CLI & profile tests (high, medium, low, text, transcription, --download-only)
bash tests/test_vllm.sh                   # Offline stub-based tests for bin/configure-vllm and bin/run-model medium --vllm
bash tests/test_omlx.sh                   # Offline stub-based tests for bin/configure-omlx and bin/run-model medium --omlx
bash tests/test_opencode_wrapper.sh       # Stubbed opencode wrapper test harness
python3 -m unittest discover -s tests     # Whisper server, OpenCode V2 contracts, and bin/test-model mock-server smoke tests
```

## Architecture

All model execution is consolidated under `bin/run-model`, which sources a declarative per-tier profile under `lib/models/{high,medium,low,text,transcription}.sh` and delegates execution to modular backend runners under `lib/`: `lib/run-model-llama-dot-cpp.sh` (`llama-server` / `llama-cli` and `llama.cpp` `--download-only`), `lib/run-model-vllm.sh` (`vllm serve` on Linux/CUDA and macOS/Apple Silicon), `lib/run-model-omlx.sh` (`omlx serve` on macOS/Apple Silicon), and `lib/run-model-whisper.sh` (`lib/whisper_server.py`):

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

With `--vllm`, `bin/run-model medium --vllm` dispatches to `lib/run-model-vllm.sh` and launches `vllm serve` under the `jzaleski/medium` alias (`--max-model-len 65536`, `HOST="0.0.0.0,::"` normalized to `--host ::`):
- **Linux/CUDA (DGX Spark GB10):** defaults to `Qwen/Qwen4-35B-A3B-FP8` (`GPU_MEMORY_UTILIZATION=0.75`, `--enable-prefix-caching`, NVFP4 KV cache, FP8 indexer, MTP-3 speculative decoding, `qwen4` parsers, Rust frontend). Explicit `-m primitive-ai/Qwen4-35B-A3B-NVFP4A16` adds its shared INT4 `lm_head` `--quantization-config`, while custom `-m` repos omit checkpoint-specific overrides.
- **macOS/Apple Silicon (`vllm-metal`):** serves `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` (~35.2 GB MLX-VLM checkpoint) with `GPU_MEMORY_UTILIZATION=0.50`, auto-downloaded `Qwen/Qwen4-35B-A3B` chat template (`tokenizer-compat/chat_template.jinja`), and `qwen3_coder`/`qwen3` parsers (text-only without MTP or prefix caching pending upstream `vllm-metal#1485`, while vision and MTP weights are already present on disk).

With `--omlx` on macOS Apple Silicon (`Darwin` + `arm64`), `bin/run-model medium --omlx` dispatches to `lib/run-model-omlx.sh`, shares the `${MODELS_DIR}/mlx-community/Qwen4-35B-A3B-oQ4e-mtp` weights with `--vllm` via a dedicated staging symlink in `~/.omlx/run-model-dir`, atomically updates `~/.omlx/model_settings.json` (`version: 4`, `model_alias: "jzaleski/medium"`, `max_context_window: 65536`, Qwen4 sampling, `mtp_enabled`, `thinking_budget_tokens: 12288`), and executes `omlx serve` with paged SSD KV cache (`~/.omlx/cache`) and `8GB` hot cache on `HOST:8080`. Loopback binds run without an API key and set `auth.skip_api_key_verification: true` in `~/.omlx/settings.json` (when no key is configured) so `/admin` opens directly without prompting to create an API key; non-loopback binds (`0.0.0.0`, `::`, `0.0.0.0,::`, etc.) automatically set `auth.allow_unauthenticated_inference: true` in `~/.omlx/settings.json` and pass an ephemeral server key when needed so `/v1/*` inference remains keyless for clients.

All GGUF and Hugging Face checkpoints share `${MODELS_DIR}/<namespace>/<model-name>` (default `~/.cache/models`) without namespace collisions across `unsloth/...`, `Qwen/...`, `primitive-ai/...`, and `mlx-community/...`. `HOST` defaults to `127.0.0.1` across all launchers; set `HOST=0.0.0.0` to expose on the LAN (or `HOST=0.0.0.0,::` for dual-stack IPv4/IPv6 — automatically normalized to `::` under `--vllm`, preserved under `--omlx`), and all inference endpoints remain keyless for clients. Listen ports default to `8080` (LLM tiers) and `8765` (transcription); override with `PORT` or `-p / --port` when running servers concurrently.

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

### Provider Configuration

The OpenCode V2 configuration (`home/.config/opencode/opencode.json`) defines three local OpenAI-compatible `providers`:
- **`local-high`** (`http://server-hostname-or-ip:server-port/v1`) → **`jzaleski/high`**: GLM-5.3-Flash 320B-A18B (`--family glm`, default) or DeepSeek-V4.1-Flash-1214 (`--family deepseek`) with BF16 multimodal projector. Universal 65,536 token context (57,344 input, 8,192 output). Text and image input capabilities (`tools: true`).
- **`local-medium`** (`http://server-hostname-or-ip:server-port/v1`) → **`jzaleski/medium`**: Qwen4-35B-A3B with BF16 multimodal projector. Universal 65,536 token context (57,344 input, 8,192 output). Text and image input capabilities (`tools: true`).
- **`local-low`** (`http://server-hostname-or-ip:server-port/v1`) → **`jzaleski/low`**: Gemma 4 26B-A4B with BF16 multimodal projector. Universal 65,536 token context (57,344 input, 8,192 output). Text and image input capabilities (`tools: true`).

Each provider's `settings.baseURL` ships templated with `http://server-hostname-or-ip:server-port/v1` placeholders rather than hardcoded hostnames or ports — replace `server-hostname-or-ip` with `localhost` (if opencode runs on the same machine) or that host's hostname/IP, and replace `server-port` with the listening port (default `8080`, or whatever `-p`/`PORT` each tier is served on). The `HOST` env var independently governs whether the underlying server binds to `127.0.0.1` (local-only) or `0.0.0.0` (LAN-reachable).

| Provider | Endpoint | Model | Context | Input | Output | Capabilities |
|----------|----------|-------|---------|-------|--------|--------------|
| `local-high` | `http://server-hostname-or-ip:server-port/v1` | `jzaleski/high` | 65,536 | 57,344 | 8,192 | text+image in, text out, tools |
| `local-medium` | `http://server-hostname-or-ip:server-port/v1` | `jzaleski/medium` | 65,536 | 57,344 | 8,192 | text+image in, text out, tools |
| `local-low` | `http://server-hostname-or-ip:server-port/v1` | `jzaleski/low` | 65,536 | 57,344 | 8,192 | text+image in, text out, tools |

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
  "model": "jzaleski/medium",
  "agent": "engineer"
}
```

- Both keys are optional — set either, both, or neither. `model` maps to OpenCode's `model` and `agent` to `default_agent`.
- Files are layered, closest wins: `~/.opencode-config` → one directory up from repo root (`<repo-root>/../.opencode-config`) → repo-root `.opencode-config` → current-directory (or `[directory]` argument) `.opencode-config`.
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
- `plugins`: disables built-in localhost scanners (`"-opencode.provider.lmstudio"`, `"-opencode.provider.ollama"`, `"-opencode.provider.vllm"`) so OpenCode does not probe ports `1234`, `11434`, or `8000` every 30s, and enables `./plugins/model-curator`
- `agents`: built-in `build` and `plan` agents are disabled (`disabled: true`)
- `experimental.subagent_depth`: `3` (supports flat `executive` orchestration and bounded peer tag-in DAGs while per-agent V2 `permissions` mechanically block upward and self recursion)
- `providers`: `local-high`, `local-medium`, and `local-low` all ship with `"baseURL": "http://server-hostname-or-ip:server-port/v1"` placeholders — replace `server-hostname-or-ip` and `server-port` with your target host/IP and port (default `8080`)
- Universal context window set to 65,536 tokens (57,344 input, 8,192 output)

### Model Curator Plugin

`home/.config/opencode/plugins/model-curator/` is a local OpenCode plugin that curates the model picker. It is enabled in `opencode.json` under `plugins`:

```json
{
  "package": "./plugins/model-curator",
  "options": {
    "allowlists": { "amazon-bedrock": [], "google-vertex": [] },
    "labels": {
      "amazon-bedrock": "Bedrock",
      "google-vertex": "Vertex AI",
      "local-high": "Local",
      "local-medium": "Local",
      "local-low": "Local"
    },
    "alphabetize": true,
    "stripRegion": true
  }
}
```

- `allowlists` — per-provider model IDs to keep; resolves by exact provider ID, case-insensitive provider ID, then `canonical` provider ID (`[]` hides all models for that provider; providers without a match keep all models, so `local-high`, `local-medium`, and `local-low` keep their configured `jzaleski/*` models)
- `excludedProviders` — optional list of provider IDs (matched case-insensitively) whose models are removed from the picker entirely while keeping their catalog available for `canonical` inheritance
- `labels` — per-provider suffix added to display names (e.g. `Gemini 4 Carbon [Vertex AI]`, `jzaleski/high [Local]`), using the same lookup order (exact → case-insensitive → `canonical`)
- `alphabetize` — order the picker by display name instead of newest-first (default: `true`)
- `stripRegion` — remove a trailing region marker such as `(Global)` or `(US)` from display names, e.g. for Bedrock cross-region inference profiles (default: `false`). Allowlisting two regions of the same model then yields identical names
- Canonical & multi-account providers: any provider declaring `"canonical": "<providerID>"` automatically inherits missing catalog models from the canonical provider without duplicating model maps. To configure multiple Vertex AI accounts with independent per-account allowlists and a shared `[Vertex AI]` label, define `identities` + `canonical` providers and hide the base `google-vertex` catalog with `"google-vertex": []`:

```json
{
  "identities": {
    "gcloud-account-1": {
      "type": "command",
      "name": "GCP (account-1)",
      "command": ["gcloud", "auth", "print-access-token", "--account=YOUR_GCP_EMAIL_1"]
    },
    "gcloud-account-2": {
      "type": "command",
      "name": "GCP (account-2)",
      "command": ["gcloud", "auth", "print-access-token", "--account=YOUR_GCP_EMAIL_2"]
    }
  },
  "providers": {
    "google-vertex-account-1": {
      "canonical": "google-vertex",
      "identity": "gcloud-account-1",
      "name": "google-vertex (account-1)",
      "settings": { "location": "global", "project": "YOUR_GCP_PROJECT_1" }
    },
    "google-vertex-account-2": {
      "canonical": "google-vertex",
      "identity": "gcloud-account-2",
      "name": "google-vertex (account-2)",
      "settings": { "location": "global", "project": "YOUR_GCP_PROJECT_2" }
    }
  },
  "plugins": [
    {
      "package": "./plugins/model-curator",
      "options": {
        "allowlists": {
          "amazon-bedrock": [],
          "google-vertex": [],
          "google-vertex-account-1": ["gemini-4-carbon", "gemini-4-hydrogen", "gemini-4-neon"],
          "google-vertex-account-2": ["claude-haiku-5-5@default", "claude-opus-5-5@default", "claude-sonnet-5-5@default"]
        },
        "labels": {
          "amazon-bedrock": "Bedrock",
          "google-vertex-account-1": "Vertex AI",
          "google-vertex-account-2": "Vertex AI",
          "local-high": "Local",
          "local-medium": "Local",
          "local-low": "Local"
        },
        "alphabetize": true,
        "stripRegion": true
      }
    }
  ]
}
```

- Models defined in `opencode.json` (`jzaleski/high`, `jzaleski/medium`, `jzaleski/low`) must **not** set `name` if they should be labeled: OpenCode re-applies a configured `name` after plugin transforms, so it always wins. Omit `name` (the model ID is shown and labeled `[Local]`) or write the label into the name yourself

## Performance Tips

- GPU acceleration enabled with flash attention by default (`--flash-attn on`) and `--n-gpu-layers -1` (`N_GPU_LAYERS=-1`)
- Standard quantization: `4` (default; `UD-Q4_K_XL`), `2`, `3`, `5`, `6`, `8` via `-q / --quantization` (`-q 8` maps to `Q8_0` on `high`; `-q 5` and `-q 6` are rejected on `high --family deepseek`)
- KV cache quantization: `q8_0` for `text` and `low`, `f16` for `high` and `medium` (`nvfp4` KV cache + `fp8` indexer for `medium --vllm` on Linux/CUDA)
- Universal context size: `65536` (64K tokens) by default; override with `-c <size>` or `CTX_SIZE`
- Batch/ubatch: `2048` / `2048` for `high`, `2048` / `1024` for `text`, `2048` / `512` for `medium` and `low`
- Memory optimizations:
  - `--load-mode mmap`: memory-maps model weights efficiently (override with `LOAD_MODE=mlock` or `-lm mlock` if needed); paired with `--lazy-mode on` and `--override-tensor per_layer_token_embd.weight=CPU` for `high --family deepseek` Engram SSD streaming
  - `--parallel 1`
  - `--fit off` (used on `high`, `low`, and `text`)
  - `--metrics` / `--slots` (opt-in observability endpoints)
- Tier-specific tuning:
  - `high` (`--family glm`, default; `GLM-5.3-Flash`): `threads=24`, `temp=1.0`, `top-k=-1`, `top-p=0.95`, `min-p=0.0`, `repeat_penalty=1.0`, `batch=2048`, `ubatch=2048`, `--lazy-mode off`, `--reasoning on`, `--reasoning-effort high`, `--chat-template-kwargs '{"reasoning_effort":"high"}'`, self-contained BF16 `mmproj-BF16.gguf`, and `draft-mtp` speculative decoding enabled by default (`--spec-draft-n-max 2`)
  - `high` (`--family deepseek`, `DeepSeek-V4.1-Flash-1214`): `threads=24`, `temp=1.0`, `top-p=1.0`, `top-k=0`, `min-p=0.0`, `repeat_penalty=1.0`, `batch=2048`, `ubatch=2048`, `--load-mode mmap`, `--lazy-mode on`, `--override-tensor per_layer_token_embd.weight=CPU`, `--reasoning on`, `--chat-template-kwargs '{"reasoning_effort":75}'` (`--no-reasoning` → `'{"enable_thinking":false}'`), self-contained BF16 `mmproj-BF16.gguf`; speculative decoding is opt-in (`--speculative` → `draft-mtp`, `--spec-draft-n-max 2`)
  - `medium` (`Qwen4-35B-A3B` GGUF): `temp=1.0`, `top-k=20`, `top-p=0.95`, `min-p=0.0`, `--presence-penalty 0.0`, `--lazy-mode off`, `--reasoning on`, `--reasoning-effort high`, `--chat-template-kwargs '{"reasoning_effort":"high"}'`, `draft-mtp` speculative decoding (`--spec-draft-n-max 2`), and self-contained BF16 `mmproj-BF16.gguf`
  - `medium --vllm` (Linux/CUDA): `Qwen/Qwen4-35B-A3B-FP8` default with `GPU_MEMORY_UTILIZATION=0.75`, `--enable-prefix-caching`, NVFP4 KV cache, FP8 indexer, MTP-3 (`num_speculative_tokens: 3`), `qwen4` parsers, and Rust frontend (`VLLM_USE_RUST_FRONTEND=1`)
  - `medium --omlx` (macOS/Apple Silicon): `mlx-community/Qwen4-35B-A3B-oQ4e-mtp` with `max_context_window: 65536`, Qwen4 sampling (`temp=1.0`, `top_p=0.95`, `top_k=20`, `min_p=0.0`, `presence_penalty=0.0`, `repetition_penalty=1.0`), `mtp_enabled` speculative decoding, `thinking_budget_tokens: 12288`, paged SSD KV cache (`~/.omlx/cache`), `8GB` hot cache, and native custom Metal kernels (built by `bin/configure-omlx` when Xcode's Metal toolchain is present)
  - `low` (`Gemma 4 26B-A4B`): `temp=1.0`, `top-p=0.95`, `top-k=64`, `min-p=0.0`, `cache K/V q8_0/q8_0`, `--reasoning off`, `--chat-template-kwargs '{"enable_thinking":false}'` (opt-in `--reasoning on` → `'{"enable_thinking":true}'`), self-contained BF16 `mmproj-BF16.gguf`, and opt-in `--speculative` (`draft-mtp`, `--spec-draft-n-max 2`)
  - `text` (`Mistral Small 3.2 24B`): `temp=0.15`, `top-k=-1`, `top-p=1.00`, `--jinja`, `--cache-ram 8192`, speculative decoding via `ngram-mod` (`--spec-ngram-mod-n-match 16 --spec-ngram-mod-n-min 4 --spec-ngram-mod-n-max 16`) or `draft-simple` when a draft model is provided
  - `transcription` (`Whisper`): auto-detects `cuda` -> `mps` -> `cpu`, disables FP16 on CPU, thread-safe transcription mutex

## Troubleshooting

**Bootstrap & missing-binary issues:**
- Run with `ASSUME_YES=true` for non-interactive mode
- If using an existing Python version manager (such as `asdf`), set `USE_EXISTING_PYTHON_MANAGER=true`
- All three LLM inference engines are opted into via `EXTENDED_BOOTSTRAP=true`; if a backend binary is missing on launch, run the remediation printed by `run-model`:
  - `EXTENDED_BOOTSTRAP=true bin/configure-llama-dot-cpp` (`llama-server` / `llama-cli`)
  - `EXTENDED_BOOTSTRAP=true bin/configure-omlx` (`omlx` on Apple Silicon macOS)
  - `EXTENDED_BOOTSTRAP=true bin/configure-vllm` (`vllm`)

**Model not loading:**
- Ensure you have enough RAM/VRAM (16GB+ for `text`, 32GB+ for `low`/`medium`, Mac Studio M3 Ultra for `high`)
- Verify model name and quantization level

**Slow inference:**
- Enable flash attention (`--flash-attn on`)
- Reduce context size (`-c 32768`)
- Use Q4 quantization (`-q 4`)

**Quality issues:**
- Sampling defaults are tuned per tier: `temp=0.15` for `text`, `temp=1.0` for `high`/`medium`/`low`
- For more creative responses, increase `temp` (e.g. `0.7`) and `top-p`
- For deterministic output, use lower temperatures

**Memory issues:**
- Reduce `CTX_SIZE` for smaller context windows
- Use lower quantization (`-q 4`)
