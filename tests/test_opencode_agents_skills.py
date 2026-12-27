from __future__ import annotations

import copy
import json
from pathlib import Path
import re
import unittest

REPO_ROOT = Path(__file__).resolve().parent.parent
OPENCODE_DIR = REPO_ROOT / "home" / ".config" / "opencode"
OPENCODE_CONFIG_PATH = OPENCODE_DIR / "opencode.json"
AGENTS_DIR = OPENCODE_DIR / "agents"
SKILLS_DIR = OPENCODE_DIR / "skills"

EXPECTED_AGENTS: tuple[str, ...] = (
    "executive",
    "engineer",
    "analyst",
    "product",
    "quality",
    "security",
    "support",
    "marketing",
    "design",
)
SPECIALIST_AGENTS: tuple[str, ...] = (
    "engineer",
    "analyst",
    "product",
    "quality",
    "security",
    "support",
    "marketing",
    "design",
)
EXPECTED_SKILLS: tuple[str, ...] = (
    "researcher",
    "planner",
    "coder",
    "reviewer",
    "finisher",
    "debugging",
    "test-driven-development",
    "verification-before-completion",
    "ingest",
    "analyze",
    "report",
    "triage",
    "backlog-shaping",
    "handoff",
    "qa-verify",
    "security-audit",
    "growth-research",
    "ux-spec",
    "writing-skills",
    "diagnosing-sessions",
    "working-document",
)
WORKING_DOCUMENT_AGENTS: tuple[str, ...] = (
    "executive",
    "engineer",
    "analyst",
    "product",
    "quality",
    "security",
    "support",
    "marketing",
    "design",
)

V1_CONFIG_KEYS: tuple[str, ...] = (
    "agent",
    "provider",
    "disabled_providers",
    "autoupdate",
    "disable",
)
V1_AGENT_FRONTMATTER_KEYS: tuple[str, ...] = (
    "permission",
    "tools",
    "disable",
    "temperature",
    "maxSteps",
    "prompt",
    "name",
)
FORBIDDEN_AGENT_FRONTMATTER_KEYS: tuple[str, ...] = (
    *V1_AGENT_FRONTMATTER_KEYS,
    "model",
)
ALLOWED_AGENT_FRONTMATTER_KEYS: frozenset[str] = frozenset(
    {"description", "mode", "permissions"}
)
VALID_PERMISSION_EFFECTS: frozenset[str] = frozenset({"allow", "deny", "ask"})
# Non-engineering specialists: edit scope is behavioral (prompt-level "what not
# to touch" principle), not mechanical. Each must declare a Commit Discipline
# section and a docs/<agent-id>/ workspace preference.
NON_ENGINEERING_SPECIALISTS: tuple[str, ...] = (
    "analyst",
    "product",
    "quality",
    "security",
    "support",
    "marketing",
    "design",
)
SPECIALIST_EDIT_SAMPLE_PATHS: tuple[str, ...] = (
    "README.md",
    "docs/example.md",
    "notes/example.md",
)
STALE_MECHANICAL_EDIT_SCOPE_RE = re.compile(
    r"mechanically scoped|[Mm]echanical permissions restrict|"
    r"`edit` permissions? (?:restrict|is restricted)|"
    r"`edit` is restricted to|strictly inside `docs/"
)
COMMIT_DISCIPLINE_HEADING_RE = re.compile(r"^## Commit Discipline\s*$", re.MULTILINE)
REQUIRED_DENIED_PROVIDERS: tuple[str, ...] = (
    "huggingface",
    "opencode",
    "openai",
    "vllm",
)
REQUIRED_LOCAL_PROVIDERS: tuple[str, ...] = (
    "local-high",
    "local-medium",
    "local-low",
)
REQUIRED_PLUGIN_PACKAGE = "./plugins/model-curator"

_SKILL_IDS_PATTERN = "|".join(re.escape(skill_id) for skill_id in EXPECTED_SKILLS)
V1_TASK_DISPATCH_RE = re.compile(r"\btask\(|`task`\s+tool", re.IGNORECASE)
V1_SKILL_NAME_PARAM_RE = re.compile(
    rf"\bskill\s*\(\s*name\s*[:=]"
    rf"|`?skill`?\s+tool\b[^.\n]{{0,80}}`?\bname\s*:\s*[\"']"
    rf"|\bname\s*:\s*[\"'](?:<[^\"']*skill[^\"']*|{_SKILL_IDS_PATTERN})[\"']"
)
RELATIVE_SKILL_ASSET_RE = re.compile(r"(?:references|prompts|templates)/")
SKILL_REF_RE = re.compile(r"\bskills/([a-z0-9-]+)\b")


def _split_frontmatter_lines(text: str) -> tuple[list[str], list[str]]:
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        raise ValueError("Missing opening frontmatter delimiter '---'")

    closing_idx: int | None = None
    for idx in range(1, len(lines)):
        if lines[idx].strip() == "---":
            closing_idx = idx
            break
    if closing_idx is None:
        raise ValueError("Missing closing frontmatter delimiter '---'")

    return lines[1:closing_idx], lines[closing_idx + 1 :]


def strip_frontmatter(text: str) -> str:
    """Return the Markdown body after the YAML frontmatter block."""
    _, body_lines = _split_frontmatter_lines(text)
    return "\n".join(body_lines)


def _parse_yaml_scalar(raw_value: str, line_no: int) -> tuple[str, bool]:
    """Parse a single-line YAML scalar, stripping inline comments and outer quotes.

    Returns ``(value, was_quoted)`` so quoted empty strings stay scalars while
    unquoted empty values (or comment-only values) can open nested blocks.
    """
    stripped = raw_value.lstrip(" ")
    if not stripped:
        return "", False

    first = stripped[0]
    if first in ('"', "'"):
        idx = 1
        chars: list[str] = []
        closed = False
        while idx < len(stripped):
            ch = stripped[idx]
            if first == '"' and ch == "\\" and idx + 1 < len(stripped):
                chars.append(stripped[idx + 1])
                idx += 2
                continue
            if first == "'" and ch == "'" and idx + 1 < len(stripped) and stripped[idx + 1] == "'":
                chars.append("'")
                idx += 2
                continue
            if ch == first:
                closed = True
                idx += 1
                break
            chars.append(ch)
            idx += 1
        if not closed:
            raise ValueError(
                f"Malformed frontmatter line {line_no}: unterminated {first} quote"
            )
        trailing = stripped[idx:].strip()
        if trailing and not trailing.startswith("#"):
            raise ValueError(
                f"Malformed frontmatter line {line_no}: unexpected trailing content {trailing!r}"
            )
        return "".join(chars), True

    if stripped.startswith("#"):
        return "", False

    uncommented = re.split(r"[ \t]+#", stripped, maxsplit=1)[0].rstrip(" \t")
    return uncommented, False


def parse_frontmatter(text: str) -> dict[str, object]:
    """Parse YAML frontmatter scalars and permissions lists using stdlib only."""
    frontmatter_lines, _ = _split_frontmatter_lines(text)
    result: dict[str, object] = {}
    current_block_key: str | None = None
    current_list: list[dict[str, str]] | None = None
    current_item: dict[str, str] | None = None
    current_mapping: dict[str, str] | None = None

    for line_no, raw_line in enumerate(frontmatter_lines, start=2):
        leading_ws = raw_line[: len(raw_line) - len(raw_line.lstrip(" \t"))]
        if "\t" in leading_ws:
            raise ValueError(
                f"Malformed frontmatter line {line_no}: tab indentation is not allowed"
            )
        if not raw_line.strip() or raw_line.lstrip(" ").startswith("#"):
            continue

        indent = len(leading_ws)
        if indent == 0:
            current_block_key = None
            current_list = None
            current_item = None
            current_mapping = None

            if ":" not in raw_line:
                raise ValueError(
                    f"Malformed frontmatter line {line_no}: expected 'key: value', got {raw_line!r}"
                )
            key_raw, val_raw = raw_line.split(":", 1)
            key = key_raw.strip()
            val, was_quoted = _parse_yaml_scalar(val_raw, line_no)
            if not key:
                raise ValueError(f"Malformed frontmatter line {line_no}: empty key")
            if val == "" and not was_quoted:
                current_block_key = key
                result[key] = []
            else:
                result[key] = val
        else:
            if current_block_key is None:
                raise ValueError(
                    f"Malformed frontmatter line {line_no}: unexpected indentation without parent key"
                )
            stripped = raw_line.lstrip(" ")
            if stripped.startswith("- "):
                if current_mapping is not None:
                    raise ValueError(
                        f"Malformed frontmatter line {line_no}: cannot mix list and mapping under {current_block_key!r}"
                    )
                if current_list is None:
                    current_list = []
                    result[current_block_key] = current_list
                entry_body = stripped[2:].strip()
                if ":" not in entry_body:
                    raise ValueError(
                        f"Malformed frontmatter list item on line {line_no}: {raw_line!r}"
                    )
                item_key, item_val_raw = entry_body.split(":", 1)
                item_key = item_key.strip()
                if not item_key:
                    raise ValueError(
                        f"Malformed frontmatter list item on line {line_no}: empty key"
                    )
                item_val, _ = _parse_yaml_scalar(item_val_raw, line_no)
                current_item = {item_key: item_val}
                current_list.append(current_item)
            else:
                if ":" not in stripped:
                    raise ValueError(
                        f"Malformed frontmatter line {line_no}: expected 'key: value', got {raw_line!r}"
                    )
                sub_key, sub_val_raw = stripped.split(":", 1)
                sub_key = sub_key.strip()
                if not sub_key:
                    raise ValueError(
                        f"Malformed frontmatter line {line_no}: empty nested key"
                    )
                sub_val, _ = _parse_yaml_scalar(sub_val_raw, line_no)
                if current_item is not None:
                    current_item[sub_key] = sub_val
                else:
                    if current_mapping is None:
                        current_mapping = {}
                        result[current_block_key] = current_mapping
                    current_mapping[sub_key] = sub_val

    if not result:
        raise ValueError("Empty frontmatter block")

    return result


def validate_opencode_config(data: dict[str, object]) -> list[str]:
    """Validate an OpenCode V2 configuration dictionary and return error messages."""
    errors: list[str] = []

    for v1_key in V1_CONFIG_KEYS:
        if v1_key in data:
            errors.append(f"Deprecated V1 top-level key present: {v1_key!r}")

    if data.get("update") != "disable":
        errors.append(
            f"Expected update == 'disable', got {data.get('update')!r}"
        )

    if data.get("default_agent") != "engineer":
        errors.append(
            f"Expected default_agent == 'engineer', got {data.get('default_agent')!r}"
        )

    expected_agents = {
        "build": {"disabled": True},
        "plan": {"disabled": True},
    }
    if data.get("agents") != expected_agents:
        errors.append(
            f"Expected agents == {expected_agents!r}, got {data.get('agents')!r}"
        )

    expected_experimental = {"subagent_depth": 3}
    if data.get("experimental") != expected_experimental:
        errors.append(
            f"Expected experimental == {expected_experimental!r}, got {data.get('experimental')!r}"
        )

    policies = data.get("policies")
    if not isinstance(policies, list):
        errors.append("Expected 'policies' to be a list")
    else:
        for provider_name in REQUIRED_DENIED_PROVIDERS:
            expected_policy = {
                "action": "provider.use",
                "resource": provider_name,
                "effect": "deny",
            }
            if expected_policy not in policies:
                errors.append(
                    f"Missing provider.use deny policy for {provider_name!r}"
                )

    providers = data.get("providers")
    if not isinstance(providers, dict):
        errors.append("Expected 'providers' to be a dict")
    else:
        for local_provider in REQUIRED_LOCAL_PROVIDERS:
            if local_provider not in providers:
                errors.append(f"Missing required local provider: {local_provider!r}")

    mcp = data.get("mcp")
    servers = mcp.get("servers") if isinstance(mcp, dict) else None
    if not isinstance(servers, dict):
        errors.append("Expected 'mcp.servers' to be a dict")
    else:
        if not servers:
            errors.append("Expected 'mcp.servers' to be non-empty")
        for server_name, server_cfg in servers.items():
            if not isinstance(server_cfg, dict) or server_cfg.get("disabled") is not True:
                errors.append(
                    f"MCP server {server_name!r} must have disabled: True"
                )

    plugins = data.get("plugins")
    if not isinstance(plugins, list):
        errors.append("Expected 'plugins' to be a list")
    else:
        has_curator = any(
            (isinstance(entry, dict) and entry.get("package") == REQUIRED_PLUGIN_PACKAGE)
            or entry == REQUIRED_PLUGIN_PACKAGE
            for entry in plugins
        )
        if not has_curator:
            errors.append(
                f"Expected plugins to include {REQUIRED_PLUGIN_PACKAGE!r}"
            )

    return errors


def _wildcard_matches(pattern: str, value: str) -> bool:
    """Whole-value wildcard matching supporting OpenCode V2 '*' and '?'."""
    regex_parts: list[str] = ["^"]
    for ch in pattern:
        if ch == "*":
            regex_parts.append(".*")
        elif ch == "?":
            regex_parts.append(".")
        else:
            regex_parts.append(re.escape(ch))
    regex_parts.append("$")
    return re.match("".join(regex_parts), value, re.DOTALL) is not None


def _resolve_permission_effect(
    permissions: list[dict[str, str]], action: str, resource: str
) -> str | None:
    """Resolve effective OpenCode V2 permission effect (last matching rule wins)."""
    resolved: str | None = None
    for rule in permissions:
        if _wildcard_matches(rule["action"], action) and _wildcard_matches(
            rule["resource"], resource
        ):
            resolved = rule["effect"]
    return resolved


def validate_agent_frontmatter(agent_id: str, fm: dict[str, object]) -> list[str]:
    """Validate OpenCode V2 agent frontmatter fields, modes, and ordered permissions."""
    errors: list[str] = []

    for forbidden_key in FORBIDDEN_AGENT_FRONTMATTER_KEYS:
        if forbidden_key in fm:
            errors.append(
                f"{agent_id}: forbidden V1/model frontmatter key present: {forbidden_key!r}"
            )

    for key in fm:
        if key not in ALLOWED_AGENT_FRONTMATTER_KEYS and key not in FORBIDDEN_AGENT_FRONTMATTER_KEYS:
            errors.append(f"{agent_id}: unexpected frontmatter key: {key!r}")

    description = fm.get("description")
    if not isinstance(description, str) or not description.strip():
        errors.append(f"{agent_id}: 'description' must be a non-empty string")

    if agent_id == "executive":
        expected_mode = "primary"
    elif agent_id in SPECIALIST_AGENTS:
        expected_mode = "all"
    else:
        errors.append(f"Unknown agent_id: {agent_id!r}")
        expected_mode = None

    if expected_mode is not None and fm.get("mode") != expected_mode:
        errors.append(
            f"{agent_id}: expected mode == {expected_mode!r}, got {fm.get('mode')!r}"
        )

    raw_permissions = fm.get("permissions")
    if not isinstance(raw_permissions, list) or not raw_permissions:
        errors.append(f"{agent_id}: 'permissions' must be a non-empty list")
        return errors

    valid_rules: list[dict[str, str]] = []
    for idx, entry in enumerate(raw_permissions):
        if not isinstance(entry, dict):
            errors.append(
                f"{agent_id}: permissions[{idx}] must be a dict, got {type(entry).__name__}"
            )
            continue
        action = entry.get("action")
        resource = entry.get("resource")
        effect = entry.get("effect")
        if (
            not isinstance(action, str)
            or not action.strip()
            or not isinstance(resource, str)
            or not resource.strip()
            or not isinstance(effect, str)
            or effect not in VALID_PERMISSION_EFFECTS
        ):
            errors.append(
                f"{agent_id}: permissions[{idx}] has invalid action/resource/effect: {entry!r}"
            )
            continue
        extra_keys = set(entry.keys()) - {"action", "resource", "effect"}
        if extra_keys:
            errors.append(
                f"{agent_id}: permissions[{idx}] has unexpected keys: {sorted(extra_keys)}"
            )
            continue
        valid_rules.append({"action": action, "resource": resource, "effect": effect})

    def _has_rule(action: str, resource: str, effect: str) -> bool:
        return any(
            r["action"] == action and r["resource"] == resource and r["effect"] == effect
            for r in valid_rules
        )

    # Recursion guards (OpenCode V2: last matching rule wins)
    exec_effect = _resolve_permission_effect(valid_rules, "subagent", "executive")
    if not _has_rule("subagent", "executive", "deny") or exec_effect != "deny":
        errors.append(
            f"{agent_id}: subagent on 'executive' must resolve to 'deny' (got {exec_effect!r})"
        )
    if agent_id in SPECIALIST_AGENTS:
        self_effect = _resolve_permission_effect(valid_rules, "subagent", agent_id)
        if not _has_rule("subagent", agent_id, "deny") or self_effect != "deny":
            errors.append(
                f"{agent_id}: subagent on {agent_id!r} must resolve to 'deny' (got {self_effect!r})"
            )

    # Ordered edit rules (OpenCode V2: last match wins)
    if agent_id == "executive":
        if not _has_rule("edit", "*", "deny"):
            errors.append("executive: missing edit deny '*' rule")
        edit_allows = [
            r for r in valid_rules if r["action"] == "edit" and r["effect"] == "allow"
        ]
        if edit_allows:
            errors.append(
                f"executive: must not have any edit allow rules, found {edit_allows!r}"
            )
        for sample_path in ("README.md", "docs/spec.md", "src/app.py"):
            resolved_edit = _resolve_permission_effect(valid_rules, "edit", sample_path)
            if resolved_edit != "deny":
                errors.append(
                    f"executive: edit on {sample_path!r} must resolve to 'deny' (got {resolved_edit!r})"
                )
    elif agent_id in SPECIALIST_AGENTS:
        edit_deny_star = [
            r
            for r in valid_rules
            if r["action"] == "edit" and r["resource"] == "*" and r["effect"] == "deny"
        ]
        if edit_deny_star:
            errors.append(
                f"{agent_id}: specialists must not have an edit deny '*' rule "
                f"(edit scope is behavioral, not mechanical): {edit_deny_star!r}"
            )
        for sample_path in SPECIALIST_EDIT_SAMPLE_PATHS:
            resolved_edit = _resolve_permission_effect(valid_rules, "edit", sample_path)
            if resolved_edit == "deny":
                errors.append(
                    f"{agent_id}: edit on {sample_path!r} must not resolve to 'deny' "
                    f"(edit scope is behavioral, not mechanical)"
                )

    return errors


def _make_valid_opencode_config() -> dict[str, object]:
    return {
        "$schema": "https://opencode.ai/config.json",
        "update": "disable",
        "agents": {
            "build": {"disabled": True},
            "plan": {"disabled": True},
        },
        "default_agent": "engineer",
        "policies": [
            {"action": "provider.use", "resource": "huggingface", "effect": "deny"},
            {"action": "provider.use", "resource": "opencode", "effect": "deny"},
            {"action": "provider.use", "resource": "openai", "effect": "deny"},
            {"action": "provider.use", "resource": "vllm", "effect": "deny"},
        ],
        "providers": {
            "local-high": {"name": "local-high"},
            "local-medium": {"name": "local-medium"},
            "local-low": {"name": "local-low"},
        },
        "experimental": {"subagent_depth": 3},
        "plugins": [{"package": "./plugins/model-curator", "options": {}}],
        "mcp": {
            "servers": {
                "github": {"type": "remote", "disabled": True},
                "playwright": {"type": "local", "disabled": True},
            }
        },
    }


def _make_valid_agent_frontmatter(agent_id: str) -> dict[str, object]:
    if agent_id == "executive":
        return {
            "description": "Top-level orchestrator.",
            "mode": "primary",
            "permissions": [
                {"action": "edit", "resource": "*", "effect": "deny"},
                {"action": "subagent", "resource": "executive", "effect": "deny"},
            ],
        }
    permissions: list[dict[str, str]] = [
        {"action": "subagent", "resource": "executive", "effect": "deny"},
        {"action": "subagent", "resource": agent_id, "effect": "deny"},
    ]
    return {
        "description": f"Valid {agent_id} specialist.",
        "mode": "all",
        "permissions": permissions,
    }


class TestValidatorCatchesBreaks(unittest.TestCase):
    def test_parse_frontmatter_rejects_missing_or_malformed(self) -> None:
        with self.assertRaises(ValueError):
            parse_frontmatter("# Just markdown without frontmatter\n")
        with self.assertRaises(ValueError):
            parse_frontmatter("---\ndescription: unclosed\n")
        with self.assertRaises(ValueError):
            parse_frontmatter("---\n---\n# Empty frontmatter\n")
        with self.assertRaises(ValueError):
            parse_frontmatter("---\nnot_a_key_value_line\n---\n")

    def test_parse_frontmatter_parses_scalars_and_permissions_list(self) -> None:
        raw = (
            "---\n"
            'description: "Quoted description"\n'
            "mode: 'all'\n"
            "permissions:\n"
            "  - action: edit\n"
            '    resource: "*"\n'
            "    effect: deny\n"
            "  - action: edit\n"
            '    resource: "docs/*"\n'
            "    effect: allow\n"
            "  - action: subagent\n"
            "    resource: executive\n"
            "    effect: deny\n"
            "---\n"
            "\n# Body\n"
        )
        parsed = parse_frontmatter(raw)
        self.assertEqual(parsed["description"], "Quoted description")
        self.assertEqual(parsed["mode"], "all")
        self.assertEqual(
            parsed["permissions"],
            [
                {"action": "edit", "resource": "*", "effect": "deny"},
                {"action": "edit", "resource": "docs/*", "effect": "allow"},
                {"action": "subagent", "resource": "executive", "effect": "deny"},
            ],
        )

    def test_validate_opencode_config_accepts_valid_v2(self) -> None:
        self.assertEqual(validate_opencode_config(_make_valid_opencode_config()), [])

    def test_validate_opencode_config_catches_v1_keys(self) -> None:
        for v1_key in ("provider", "autoupdate", "disabled_providers", "agent", "disable"):
            with self.subTest(v1_key=v1_key):
                broken = copy.deepcopy(_make_valid_opencode_config())
                broken[v1_key] = True
                errors = validate_opencode_config(broken)
                self.assertTrue(
                    any(v1_key in err for err in errors),
                    f"Expected validator to flag V1 key {v1_key!r}, got {errors}",
                )

    def test_validate_opencode_config_catches_wrong_subagent_depth_and_mcp(self) -> None:
        broken_depth = copy.deepcopy(_make_valid_opencode_config())
        broken_depth["experimental"] = {"subagent_depth": 1}
        errors = validate_opencode_config(broken_depth)
        self.assertTrue(any("subagent_depth" in err for err in errors), errors)

        broken_mcp = copy.deepcopy(_make_valid_opencode_config())
        mcp = broken_mcp["mcp"]
        assert isinstance(mcp, dict)
        servers = mcp["servers"]
        assert isinstance(servers, dict)
        servers["github"] = {"type": "remote", "disabled": False}
        mcp_errors = validate_opencode_config(broken_mcp)
        self.assertTrue(any("github" in err for err in mcp_errors), mcp_errors)

    def test_validate_opencode_config_catches_missing_policy_provider_or_plugin(
        self,
    ) -> None:
        missing_policy = copy.deepcopy(_make_valid_opencode_config())
        missing_policy["policies"] = [
            {"action": "provider.use", "resource": "opencode", "effect": "deny"},
        ]
        policy_errors = validate_opencode_config(missing_policy)
        self.assertTrue(
            any("huggingface" in err for err in policy_errors), policy_errors
        )
        self.assertTrue(any("openai" in err for err in policy_errors), policy_errors)
        self.assertTrue(any("vllm" in err for err in policy_errors), policy_errors)

        missing_provider = copy.deepcopy(_make_valid_opencode_config())
        providers = missing_provider["providers"]
        assert isinstance(providers, dict)
        del providers["local-low"]
        provider_errors = validate_opencode_config(missing_provider)
        self.assertTrue(
            any("local-low" in err for err in provider_errors), provider_errors
        )

        missing_plugin = copy.deepcopy(_make_valid_opencode_config())
        missing_plugin["plugins"] = []
        plugin_errors = validate_opencode_config(missing_plugin)
        self.assertTrue(
            any("model-curator" in err for err in plugin_errors), plugin_errors
        )

    def test_validate_agent_frontmatter_accepts_valid_roster(self) -> None:
        for agent_id in EXPECTED_AGENTS:
            with self.subTest(agent_id=agent_id):
                fm = _make_valid_agent_frontmatter(agent_id)
                self.assertEqual(validate_agent_frontmatter(agent_id, fm), [])

    def test_validate_agent_frontmatter_catches_v1_key_and_model(self) -> None:
        for forbidden_key in ("permission", "tools", "disable", "temperature", "maxSteps", "prompt", "name", "model"):
            with self.subTest(key=forbidden_key):
                fm = _make_valid_agent_frontmatter("engineer")
                fm[forbidden_key] = "bad"
                errors = validate_agent_frontmatter("engineer", fm)
                self.assertTrue(
                    any(forbidden_key in err for err in errors),
                    f"Expected error mentioning {forbidden_key!r}, got {errors}",
                )

    def test_validate_agent_frontmatter_catches_wrong_mode(self) -> None:
        exec_fm = _make_valid_agent_frontmatter("executive")
        exec_fm["mode"] = "all"
        exec_errors = validate_agent_frontmatter("executive", exec_fm)
        self.assertTrue(any("mode" in err for err in exec_errors), exec_errors)

        eng_fm = _make_valid_agent_frontmatter("engineer")
        eng_fm["mode"] = "primary"
        eng_errors = validate_agent_frontmatter("engineer", eng_fm)
        self.assertTrue(any("mode" in err for err in eng_errors), eng_errors)

    def test_validate_agent_frontmatter_catches_missing_recursion_guards(self) -> None:
        missing_self = _make_valid_agent_frontmatter("engineer")
        missing_self["permissions"] = [
            {"action": "subagent", "resource": "executive", "effect": "deny"},
        ]
        self_errors = validate_agent_frontmatter("engineer", missing_self)
        self.assertTrue(any("engineer" in err for err in self_errors), self_errors)

        missing_exec = _make_valid_agent_frontmatter("engineer")
        missing_exec["permissions"] = [
            {"action": "subagent", "resource": "engineer", "effect": "deny"},
        ]
        exec_errors = validate_agent_frontmatter("engineer", missing_exec)
        self.assertTrue(any("executive" in err for err in exec_errors), exec_errors)

        exec_missing_self = _make_valid_agent_frontmatter("executive")
        exec_missing_self["permissions"] = [
            {"action": "edit", "resource": "*", "effect": "deny"},
        ]
        exec_self_errors = validate_agent_frontmatter("executive", exec_missing_self)
        self.assertTrue(
            any("executive" in err for err in exec_self_errors), exec_self_errors
        )

    def test_validate_agent_frontmatter_catches_specialist_edit_scoping(self) -> None:
        for agent_id in SPECIALIST_AGENTS:
            with self.subTest(agent_id=agent_id, case="deny-star-then-docs-allow"):
                fm = _make_valid_agent_frontmatter(agent_id)
                fm["permissions"] = [
                    {"action": "edit", "resource": "*", "effect": "deny"},
                    {"action": "edit", "resource": "docs/*", "effect": "allow"},
                    {"action": "subagent", "resource": "executive", "effect": "deny"},
                    {"action": "subagent", "resource": agent_id, "effect": "deny"},
                ]
                errors = validate_agent_frontmatter(agent_id, fm)
                self.assertTrue(
                    any("edit deny '*'" in err for err in errors),
                    f"Expected specialist edit deny '*' error for {agent_id}, got {errors}",
                )
                self.assertTrue(
                    any("README.md" in err for err in errors),
                    f"Expected root-path edit denial error for {agent_id}, got {errors}",
                )
            with self.subTest(agent_id=agent_id, case="root-path-deny"):
                fm = _make_valid_agent_frontmatter(agent_id)
                perms = fm["permissions"]
                assert isinstance(perms, list)
                perms.append({"action": "edit", "resource": "README.md", "effect": "deny"})
                errors = validate_agent_frontmatter(agent_id, fm)
                self.assertTrue(
                    any("README.md" in err for err in errors),
                    f"Expected root-path edit denial error for {agent_id}, got {errors}",
                )

    def test_validate_agent_frontmatter_catches_executive_edit_allow(self) -> None:
        fm = _make_valid_agent_frontmatter("executive")
        fm["permissions"] = [
            {"action": "edit", "resource": "*", "effect": "deny"},
            {"action": "edit", "resource": "docs/*", "effect": "allow"},
            {"action": "subagent", "resource": "executive", "effect": "deny"},
        ]
        errors = validate_agent_frontmatter("executive", fm)
        self.assertTrue(any("edit" in err for err in errors), errors)

    def test_validate_agent_frontmatter_catches_invalid_permission_entry(self) -> None:
        fm = _make_valid_agent_frontmatter("engineer")
        fm["permissions"] = [
            {"action": "subagent", "resource": "executive", "effect": "maybe"},
            {"action": "subagent", "resource": "engineer", "effect": "deny"},
        ]
        errors = validate_agent_frontmatter("engineer", fm)
        self.assertTrue(any("permissions[0]" in err for err in errors), errors)

    def test_v1_task_dispatch_regex_distinguishes_calls_from_prose(self) -> None:
        self.assertIsNotNone(V1_TASK_DISPATCH_RE.search('Call task(subagent_type="general")'))
        self.assertIsNotNone(V1_TASK_DISPATCH_RE.search("Use the `task` tool to dispatch"))
        self.assertIsNone(
            V1_TASK_DISPATCH_RE.search("cannot complete the task (see criteria above)")
        )

    def test_v1_skill_name_param_regex_catches_v1_and_allows_non_skill_uses(self) -> None:
        true_positives = (
            'Invoke the `skill` tool with `name: "triage"`',
            'Call skill(name: "planner") before coding',
            'Use name: "qa-verify" to run verification',
            'Invoke `skill` with name: "<skill-id>"',
        )
        for sample in true_positives:
            with self.subTest(positive=sample):
                self.assertIsNotNone(
                    V1_SKILL_NAME_PARAM_RE.search(sample),
                    f"Expected V1 skill name: match for {sample!r}",
                )

        true_negatives = (
            "getByRole('button', { name: 'Save' })",
            "getByRole('heading', { name: '...' })",
            "Use the `skill` tool with `id: \"triage\"`",
        )
        for sample in true_negatives:
            with self.subTest(negative=sample):
                self.assertIsNone(
                    V1_SKILL_NAME_PARAM_RE.search(sample),
                    f"Unexpected V1 skill name: match for {sample!r}",
                )

        with_frontmatter = (
            "---\n"
            "name: triage\n"
            'description: "Use when triaging."\n'
            "---\n"
            "\nInvoke the `skill` tool with `id: \"triage\"`.\n"
        )
        self.assertIsNone(
            V1_SKILL_NAME_PARAM_RE.search(strip_frontmatter(with_frontmatter))
        )

    def test_parse_frontmatter_handles_colons_comments_tabs_and_empty_block(self) -> None:
        raw = (
            "---\n"
            "# Full-line comment\n"
            'description: "Note: keep # inside quotes" # trailing comment\n'
            "mode: all # V2 mode\n"
            "tag: foo#bar # unspaced hash preserved\n"
            "accent: '#ff6b6b'\n"
            "permissions: # guardrails\n"
            "  # Indented comment\n"
            "  - action: subagent # inline comment\n"
            "    resource: executive\n"
            "    effect: deny\n"
            "---\n"
            "# Body\n"
        )
        parsed = parse_frontmatter(raw)
        self.assertEqual(parsed["description"], "Note: keep # inside quotes")
        self.assertEqual(parsed["mode"], "all")
        self.assertEqual(parsed["tag"], "foo#bar")
        self.assertEqual(parsed["accent"], "#ff6b6b")
        self.assertEqual(
            parsed["permissions"],
            [{"action": "subagent", "resource": "executive", "effect": "deny"}],
        )

        with self.assertRaises(ValueError):
            parse_frontmatter("---\npermissions:\n\t- action: edit\n---\n")

        empty_block = parse_frontmatter(
            "---\ndescription: test\nmode: all\npermissions:\n---\n"
        )
        self.assertEqual(empty_block["permissions"], [])
        self.assertTrue(validate_agent_frontmatter("engineer", empty_block))

    def test_validate_agent_frontmatter_catches_trailing_wildcard_override(self) -> None:
        # Trailing subagent wildcard allow overrides earlier deny
        trailing_subagent_wild = _make_valid_agent_frontmatter("engineer")
        perms = trailing_subagent_wild["permissions"]
        assert isinstance(perms, list)
        perms.append({"action": "subagent", "resource": "*", "effect": "allow"})
        wild_errors = validate_agent_frontmatter("engineer", trailing_subagent_wild)
        self.assertTrue(
            any("executive" in err or "engineer" in err for err in wild_errors),
            f"Expected trailing wildcard subagent allow to fail, got {wild_errors}",
        )

        # Trailing subagent executive ask overrides earlier deny
        trailing_exec_ask = _make_valid_agent_frontmatter("quality")
        quality_perms = trailing_exec_ask["permissions"]
        assert isinstance(quality_perms, list)
        quality_perms.append({"action": "subagent", "resource": "executive", "effect": "ask"})
        ask_errors = validate_agent_frontmatter("quality", trailing_exec_ask)
        self.assertTrue(
            any("executive" in err for err in ask_errors),
            f"Expected trailing executive ask to fail, got {ask_errors}",
        )

        # Trailing edit wildcard deny re-introduces mechanical scoping on a specialist
        trailing_edit_wild = _make_valid_agent_frontmatter("product")
        prod_perms = trailing_edit_wild["permissions"]
        assert isinstance(prod_perms, list)
        prod_perms.append({"action": "edit", "resource": "*", "effect": "deny"})
        edit_errors = validate_agent_frontmatter("product", trailing_edit_wild)
        self.assertTrue(
            any("edit" in err for err in edit_errors),
            f"Expected trailing edit wildcard deny to fail, got {edit_errors}",
        )

        # Trailing action wildcard allow defeats executive edit & subagent denies
        trailing_all_wild = _make_valid_agent_frontmatter("executive")
        exec_perms = trailing_all_wild["permissions"]
        assert isinstance(exec_perms, list)
        exec_perms.append({"action": "*", "resource": "*", "effect": "allow"})
        exec_wild_errors = validate_agent_frontmatter("executive", trailing_all_wild)
        self.assertTrue(
            any("edit" in err for err in exec_wild_errors)
            and any("executive" in err for err in exec_wild_errors),
            f"Expected trailing *:* allow to fail executive checks, got {exec_wild_errors}",
        )


class TestOpencodeRepositoryContracts(unittest.TestCase):
    def test_opencode_json_v2_contract(self) -> None:
        data = json.loads(OPENCODE_CONFIG_PATH.read_text(encoding="utf-8"))
        self.assertIsInstance(data, dict)
        errors = validate_opencode_config(data)
        self.assertEqual(errors, [], f"opencode.json contract violations: {errors}")

    def test_opencode_json_tiered_local_providers(self) -> None:
        data = json.loads(OPENCODE_CONFIG_PATH.read_text(encoding="utf-8"))
        providers = data["providers"]
        curator = next(
            entry
            for entry in data["plugins"]
            if isinstance(entry, dict) and entry.get("package") == REQUIRED_PLUGIN_PACKAGE
        )
        labels = curator["options"]["labels"]
        for disabled_plugin in (
            "-opencode.provider.lmstudio",
            "-opencode.provider.ollama",
            "-opencode.provider.vllm",
        ):
            self.assertIn(disabled_plugin, data["plugins"])

        self.assertNotIn("local-multi", providers)
        self.assertNotIn("local-multi", labels)
        self.assertNotIn("local-text", providers)
        self.assertNotIn("local-text", labels)

        expected_tiers = (
            ("local-high", "jzaleski/high", ["text", "image"]),
            ("local-medium", "jzaleski/medium", ["text", "image"]),
            ("local-low", "jzaleski/low", ["text", "image"]),
        )
        for provider_id, model_id, expected_input in expected_tiers:
            with self.subTest(provider_id=provider_id):
                self.assertIn(provider_id, providers)
                provider = providers[provider_id]
                self.assertEqual(
                    provider["settings"]["baseURL"],
                    "http://server-hostname-or-ip:server-port/v1",
                )
                models = provider["models"]
                self.assertIn(model_id, models)
                model = models[model_id]
                self.assertNotIn("name", model)
                self.assertEqual(
                    model["limit"],
                    {"context": 65536, "input": 57344, "output": 8192},
                )
                caps = model["capabilities"]
                self.assertIs(caps["tools"], True)
                self.assertEqual(caps["input"], expected_input)
                self.assertEqual(caps["output"], ["text"])
                self.assertEqual(labels.get(provider_id), "Local")

    def test_exact_agent_roster_and_no_retired_data(self) -> None:
        self.assertFalse(
            (AGENTS_DIR / "data.md").exists(),
            "Retired agents/data.md must not exist",
        )
        found = sorted(p.stem for p in AGENTS_DIR.glob("*.md"))
        self.assertEqual(found, sorted(EXPECTED_AGENTS))

    def test_agent_frontmatter_v2_only(self) -> None:
        for agent_id in EXPECTED_AGENTS:
            with self.subTest(agent_id=agent_id):
                path = AGENTS_DIR / f"{agent_id}.md"
                fm = parse_frontmatter(path.read_text(encoding="utf-8"))
                for forbidden in FORBIDDEN_AGENT_FRONTMATTER_KEYS:
                    self.assertNotIn(
                        forbidden,
                        fm,
                        f"{agent_id}.md contains forbidden V1/model frontmatter key: {forbidden}",
                    )
                unexpected = set(fm.keys()) - ALLOWED_AGENT_FRONTMATTER_KEYS
                self.assertEqual(
                    unexpected,
                    set(),
                    f"{agent_id}.md contains unexpected frontmatter keys: {unexpected}",
                )

    def test_agent_permissions_order_and_guardrails(self) -> None:
        for agent_id in EXPECTED_AGENTS:
            with self.subTest(agent_id=agent_id):
                path = AGENTS_DIR / f"{agent_id}.md"
                fm = parse_frontmatter(path.read_text(encoding="utf-8"))
                errors = validate_agent_frontmatter(agent_id, fm)
                self.assertEqual(
                    errors,
                    [],
                    f"{agent_id}.md failed frontmatter/permission validation: {errors}",
                )

    def test_agents_v2_tool_and_interactivity_contracts(self) -> None:
        for agent_id in EXPECTED_AGENTS:
            with self.subTest(agent_id=agent_id):
                text = (AGENTS_DIR / f"{agent_id}.md").read_text(encoding="utf-8")
                body = strip_frontmatter(text)
                self.assertIn(
                    "Tool Usage Instructions (CRITICAL)",
                    body,
                    f"{agent_id}.md missing Tool Usage Instructions (CRITICAL)",
                )
                self.assertIn(
                    "NEEDS_HUMAN_DECISION",
                    body,
                    f"{agent_id}.md missing NEEDS_HUMAN_DECISION escalation contract",
                )
                self.assertNotIn(
                    "subagent_type",
                    body,
                    f"{agent_id}.md contains V1 subagent_type reference",
                )
                self.assertIsNone(
                    V1_SKILL_NAME_PARAM_RE.search(body),
                    f"{agent_id}.md contains V1 skill name: parameter",
                )
                self.assertIsNone(
                    V1_TASK_DISPATCH_RE.search(body),
                    f"{agent_id}.md contains V1 task tool dispatch wording",
                )

    def test_analyst_allows_commits(self) -> None:
        text = (AGENTS_DIR / "analyst.md").read_text(encoding="utf-8")
        self.assertNotIn(
            "do not commit",
            text.lower(),
            "analyst.md must not contain a 'Do not commit' prohibition",
        )

    def test_executive_still_denies_all_edits(self) -> None:
        fm = parse_frontmatter(
            (AGENTS_DIR / "executive.md").read_text(encoding="utf-8")
        )
        perms = fm.get("permissions")
        assert isinstance(perms, list)
        self.assertIn({"action": "edit", "resource": "*", "effect": "deny"}, perms)
        for sample_path in ("README.md", "docs/executive/notes.md", "src/app.py"):
            self.assertEqual(
                _resolve_permission_effect(perms, "edit", sample_path), "deny"
            )

    def test_no_specialist_has_edit_deny_star(self) -> None:
        for agent_id in SPECIALIST_AGENTS:
            with self.subTest(agent_id=agent_id):
                fm = parse_frontmatter(
                    (AGENTS_DIR / f"{agent_id}.md").read_text(encoding="utf-8")
                )
                perms = fm.get("permissions")
                assert isinstance(perms, list)
                self.assertNotIn(
                    {"action": "edit", "resource": "*", "effect": "deny"},
                    perms,
                    f"{agent_id}.md must not mechanically deny edit '*'",
                )
                self.assertFalse(
                    any(r.get("action") == "edit" for r in perms),
                    f"{agent_id}.md must not declare any edit permission rules: {perms!r}",
                )

    def test_non_engineering_specialists_commit_discipline_and_workspace(self) -> None:
        for agent_id in NON_ENGINEERING_SPECIALISTS:
            with self.subTest(agent_id=agent_id):
                body = strip_frontmatter(
                    (AGENTS_DIR / f"{agent_id}.md").read_text(encoding="utf-8")
                )
                heading = COMMIT_DISCIPLINE_HEADING_RE.search(body)
                self.assertIsNotNone(
                    heading, f"{agent_id}.md missing '## Commit Discipline' section"
                )
                assert heading is not None
                rest = body[heading.end():]
                next_heading = re.search(r"^## ", rest, re.MULTILINE)
                section = rest[: next_heading.start()] if next_heading else rest
                self.assertRegex(
                    section.lower(),
                    r"never push",
                    f"{agent_id}.md Commit Discipline must state never pushing",
                )
                self.assertRegex(
                    section.lower(),
                    r"force-push",
                    f"{agent_id}.md Commit Discipline must forbid force-push",
                )
                self.assertIn(
                    f"docs/{agent_id}/",
                    body,
                    f"{agent_id}.md must declare docs/{agent_id}/ workspace preference",
                )
                self.assertNotIn(
                    "do not commit",
                    body.lower(),
                    f"{agent_id}.md must not prohibit committing own verified work",
                )
                self.assertIsNone(
                    STALE_MECHANICAL_EDIT_SCOPE_RE.search(body),
                    f"{agent_id}.md still claims a mechanical edit-scope restriction",
                )

    def test_exact_skill_roster_and_sdo_hygiene(self) -> None:
        for retired in ("scope", "refine"):
            self.assertFalse(
                (SKILLS_DIR / retired).exists(),
                f"Retired skill directory skills/{retired} must not exist",
            )
        found = sorted(p.name for p in SKILLS_DIR.iterdir() if p.is_dir())
        self.assertEqual(found, sorted(EXPECTED_SKILLS))

        for skill_id in EXPECTED_SKILLS:
            with self.subTest(skill_id=skill_id):
                skill_md = SKILLS_DIR / skill_id / "SKILL.md"
                self.assertTrue(skill_md.is_file(), f"Missing {skill_md}")
                text = skill_md.read_text(encoding="utf-8")
                fm = parse_frontmatter(text)
                self.assertEqual(
                    fm.get("name"),
                    skill_id,
                    f"{skill_id}/SKILL.md frontmatter name must match directory ID",
                )
                description = fm.get("description")
                self.assertIsInstance(description, str)
                assert isinstance(description, str)
                self.assertTrue(
                    description.startswith("Use when "),
                    f"{skill_id}/SKILL.md description must start with 'Use when ': {description!r}",
                )
                body = strip_frontmatter(text)
                self.assertNotIn(
                    "mode: required",
                    text,
                    f"{skill_id}/SKILL.md contains stale 'mode: required'",
                )
                self.assertNotIn(
                    "subagent_type",
                    body,
                    f"{skill_id}/SKILL.md contains stale 'subagent_type'",
                )
                self.assertIsNone(
                    V1_SKILL_NAME_PARAM_RE.search(body),
                    f"{skill_id}/SKILL.md contains V1 skill name: parameter",
                )
                self.assertIsNone(
                    V1_TASK_DISPATCH_RE.search(body),
                    f"{skill_id}/SKILL.md contains V1 task tool dispatch wording",
                )

    def test_working_document_skill_contract(self) -> None:
        text = (SKILLS_DIR / "working-document" / "SKILL.md").read_text(encoding="utf-8")
        body = strip_frontmatter(text)
        for required in (
            "WORKING-DOCUMENT.md",
            "## Status & next steps",
            "_Last updated:",
            "## Session log",
            "### Session N summary",
            "## How to resume in a new session",
            "Pending decisions",
            "Blocked",
            "Nothing was mutated in any external system",
            "NEXT_SESSION.md",
            "BEGIN EXPORT",
        ):
            with self.subTest(required=required):
                self.assertIn(required, body, f"working-document missing {required!r}")

    def test_agents_wire_in_working_document(self) -> None:
        for agent_id in WORKING_DOCUMENT_AGENTS:
            with self.subTest(agent_id=agent_id):
                body = strip_frontmatter(
                    (AGENTS_DIR / f"{agent_id}.md").read_text(encoding="utf-8")
                )
                self.assertIn(
                    "skills/working-document",
                    body,
                    f"{agent_id}.md must reference skills/working-document",
                )
                self.assertIn("WORKING-DOCUMENT.md", body)
                self.assertNotIn("session-handoff", body)

    def test_skill_single_file_and_cross_references(self) -> None:
        valid_skill_ids = frozenset(EXPECTED_SKILLS)

        for skill_id in EXPECTED_SKILLS:
            with self.subTest(skill_dir=skill_id):
                skill_dir = SKILLS_DIR / skill_id
                entries = sorted(p.name for p in skill_dir.iterdir())
                self.assertEqual(
                    entries,
                    ["SKILL.md"],
                    f"skills/{skill_id} violates single-file invariant: {entries}",
                )
                text = (skill_dir / "SKILL.md").read_text(encoding="utf-8")
                self.assertIsNone(
                    RELATIVE_SKILL_ASSET_RE.search(text),
                    f"skills/{skill_id}/SKILL.md contains relative references/prompts/templates path",
                )
                for referenced in SKILL_REF_RE.findall(text):
                    self.assertIn(
                        referenced,
                        valid_skill_ids,
                        f"skills/{skill_id}/SKILL.md references unknown skill: skills/{referenced}",
                    )

        for agent_id in EXPECTED_AGENTS:
            with self.subTest(agent_refs=agent_id):
                text = (AGENTS_DIR / f"{agent_id}.md").read_text(encoding="utf-8")
                for referenced in SKILL_REF_RE.findall(text):
                    self.assertIn(
                        referenced,
                        valid_skill_ids,
                        f"agents/{agent_id}.md references unknown skill: skills/{referenced}",
                    )

    def test_security_agent_and_audit_contracts(self) -> None:
        agent_body = strip_frontmatter(
            (AGENTS_DIR / "security.md").read_text(encoding="utf-8")
        )
        for required_ref in (
            "skills/security-audit",
            "skills/debugging",
            "skills/verification-before-completion",
            "skills/working-document",
            "docs/security/",
        ):
            with self.subTest(agent_ref=required_ref):
                self.assertIn(required_ref, agent_body)

        self.assertRegex(agent_body.lower(), r"redact")
        self.assertRegex(agent_body.lower(), r"test suites?|application.*tests?")

        skill_text = (SKILLS_DIR / "security-audit" / "SKILL.md").read_text(
            encoding="utf-8"
        )
        skill_body = strip_frontmatter(skill_text)
        for required_token in (
            "gitleaks",
            "gitleaks dir --redact",
            "osv-scanner",
            "PARTIAL",
            "BLOCKED",
            "N/A",
            "NEEDS_HUMAN_DECISION",
        ):
            with self.subTest(skill_token=required_token):
                self.assertIn(required_token, skill_body)
        self.assertNotIn(
            "gitleaks detect --redact",
            skill_body,
            "security-audit/SKILL.md must not use legacy 'gitleaks detect --redact' without --no-git",
        )
        self.assertRegex(skill_body.lower(), r"redact")
        self.assertRegex(skill_body.lower(), r"auth.*permission|permission.*boundar")

    def test_quality_security_boundary_and_triage_routing(self) -> None:
        qa_skill_body = strip_frontmatter(
            (SKILLS_DIR / "qa-verify" / "SKILL.md").read_text(encoding="utf-8")
        )
        self.assertNotIn("Auth & permission boundaries", qa_skill_body)
        self.assertIn("security-audit", qa_skill_body)

        quality_body = strip_frontmatter(
            (AGENTS_DIR / "quality.md").read_text(encoding="utf-8")
        )
        self.assertNotIn("auth/permission edges", quality_body)
        self.assertIn("`security`", quality_body)

        triage_body = strip_frontmatter(
            (SKILLS_DIR / "triage" / "SKILL.md").read_text(encoding="utf-8")
        )
        self.assertIn("10 buckets", triage_body)
        self.assertIn("8 specialist lanes", triage_body)
        self.assertIn("skills/security-audit", triage_body)
        self.assertNotIn("9 buckets", triage_body)
        self.assertNotIn("7 specialist lanes", triage_body)

        vbc_body = strip_frontmatter(
            (SKILLS_DIR / "verification-before-completion" / "SKILL.md").read_text(
                encoding="utf-8"
            )
        )
        self.assertIn("all 9 agents", vbc_body)
        self.assertIn("`security`", vbc_body)

        exec_body = strip_frontmatter(
            (AGENTS_DIR / "executive.md").read_text(encoding="utf-8")
        )
        self.assertIn("`security`", exec_body)
        self.assertIn("skills/security-audit", exec_body)

        eng_body = strip_frontmatter(
            (AGENTS_DIR / "engineer.md").read_text(encoding="utf-8")
        )
        self.assertIn("`security`", eng_body)
        self.assertIn("skills/security-audit", eng_body)

        for peer_id in ("product", "support"):
            with self.subTest(peer_id=peer_id):
                peer_body = strip_frontmatter(
                    (AGENTS_DIR / f"{peer_id}.md").read_text(encoding="utf-8")
                )
                self.assertIn("`security`", peer_body)
                self.assertIn("skills/security-audit", peer_body)
                self.assertIn("8 specialist lanes", peer_body)
                self.assertNotIn("7 specialist lanes", peer_body)

    def test_install_dependencies_includes_security_scanners(self) -> None:
        install_text = (REPO_ROOT / "bin" / "install-dependencies").read_text(
            encoding="utf-8"
        )
        self.assertRegex(install_text, r"(?m)^\s*gitleaks\s*\\?$")
        self.assertRegex(install_text, r"(?m)^\s*osv-scanner\s*\\?$")


if __name__ == "__main__":
    unittest.main()
