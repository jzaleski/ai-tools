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
    "qa",
    "support",
    "marketing",
    "design",
)
SPECIALIST_AGENTS: tuple[str, ...] = (
    "engineer",
    "analyst",
    "product",
    "qa",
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
    "growth-research",
    "ux-spec",
    "writing-skills",
    "diagnosing-sessions",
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
DOCS_SCOPED_EDIT_GLOBS: dict[str, str] = {
    "product": "docs/*",
    "support": "docs/support/*",
    "marketing": "docs/marketing/*",
    "design": "docs/design/*",
}
REQUIRED_DENIED_PROVIDERS: tuple[str, ...] = ("opencode", "openai", "vllm")
REQUIRED_LOCAL_PROVIDERS: tuple[str, ...] = ("local-multi", "local-text")
REQUIRED_PLUGIN_PACKAGE = "./plugins/model-curator"

V1_TASK_DISPATCH_RE = re.compile(r"\btask\(|`task`\s+tool", re.IGNORECASE)
V1_SKILL_NAME_PARAM_RE = re.compile(r'name:\s*"(?:<skill|ingest")')
RELATIVE_SKILL_ASSET_RE = re.compile(r"(?:references|prompts|templates)/")
SKILL_REF_RE = re.compile(r"\bskills/([a-z0-9-]+)\b")


def _strip_quotes(value: str) -> str:
    stripped = value.strip()
    if len(stripped) >= 2 and stripped[0] == stripped[-1] and stripped[0] in ('"', "'"):
        return stripped[1:-1]
    return stripped


def parse_frontmatter(text: str) -> dict[str, object]:
    """Parse YAML frontmatter scalars and permissions lists using stdlib only."""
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

    frontmatter_lines = lines[1:closing_idx]
    result: dict[str, object] = {}
    current_block_key: str | None = None
    current_list: list[dict[str, str]] | None = None
    current_item: dict[str, str] | None = None
    current_mapping: dict[str, str] | None = None

    for line_no, raw_line in enumerate(frontmatter_lines, start=2):
        if not raw_line.strip() or raw_line.lstrip().startswith("#"):
            continue

        indent = len(raw_line) - len(raw_line.lstrip(" "))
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
            val = val_raw.strip()
            if not key:
                raise ValueError(f"Malformed frontmatter line {line_no}: empty key")
            if val == "":
                current_block_key = key
                result[key] = []
            else:
                result[key] = _strip_quotes(val)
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
                item_key, item_val = entry_body.split(":", 1)
                item_key = item_key.strip()
                if not item_key:
                    raise ValueError(
                        f"Malformed frontmatter list item on line {line_no}: empty key"
                    )
                current_item = {item_key: _strip_quotes(item_val)}
                current_list.append(current_item)
            else:
                if ":" not in stripped:
                    raise ValueError(
                        f"Malformed frontmatter line {line_no}: expected 'key: value', got {raw_line!r}"
                    )
                sub_key, sub_val = stripped.split(":", 1)
                sub_key = sub_key.strip()
                if not sub_key:
                    raise ValueError(
                        f"Malformed frontmatter line {line_no}: empty nested key"
                    )
                if current_item is not None:
                    current_item[sub_key] = _strip_quotes(sub_val)
                else:
                    if current_mapping is None:
                        current_mapping = {}
                        result[current_block_key] = current_mapping
                    current_mapping[sub_key] = _strip_quotes(sub_val)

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
    if not isinstance(mcp, dict) or not isinstance(mcp.get("servers"), dict):
        errors.append("Expected 'mcp.servers' to be a dict")
    else:
        servers = mcp["servers"]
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

    # Recursion guards
    if not _has_rule("subagent", "executive", "deny"):
        errors.append(
            f"{agent_id}: missing recursion guard denying subagent on 'executive'"
        )
    if agent_id in SPECIALIST_AGENTS and not _has_rule("subagent", agent_id, "deny"):
        errors.append(
            f"{agent_id}: missing self-recursion guard denying subagent on {agent_id!r}"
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
    elif agent_id in DOCS_SCOPED_EDIT_GLOBS:
        expected_glob = DOCS_SCOPED_EDIT_GLOBS[agent_id]
        deny_star_indices = [
            idx
            for idx, r in enumerate(valid_rules)
            if r["action"] == "edit" and r["resource"] == "*" and r["effect"] == "deny"
        ]
        allow_glob_indices = [
            idx
            for idx, r in enumerate(valid_rules)
            if r["action"] == "edit"
            and r["resource"] == expected_glob
            and r["effect"] == "allow"
        ]
        if not deny_star_indices:
            errors.append(f"{agent_id}: missing edit deny '*' rule")
        if not allow_glob_indices:
            errors.append(
                f"{agent_id}: missing edit allow {expected_glob!r} rule"
            )
        if deny_star_indices and allow_glob_indices:
            if max(deny_star_indices) >= min(allow_glob_indices):
                errors.append(
                    f"{agent_id}: edit rule order invalid — edit deny '*' must appear strictly before edit allow {expected_glob!r} (last match wins)"
                )
        unexpected_edit_allows = [
            r
            for r in valid_rules
            if r["action"] == "edit"
            and r["effect"] == "allow"
            and r["resource"] != expected_glob
        ]
        if unexpected_edit_allows:
            errors.append(
                f"{agent_id}: unexpected edit allow rule outside {expected_glob!r}: {unexpected_edit_allows!r}"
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
            {"action": "provider.use", "resource": "opencode", "effect": "deny"},
            {"action": "provider.use", "resource": "openai", "effect": "deny"},
            {"action": "provider.use", "resource": "vllm", "effect": "deny"},
        ],
        "providers": {
            "local-multi": {"name": "local-multi"},
            "local-text": {"name": "local-text"},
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
    permissions: list[dict[str, str]] = []
    if agent_id in DOCS_SCOPED_EDIT_GLOBS:
        permissions.append({"action": "edit", "resource": "*", "effect": "deny"})
        permissions.append(
            {
                "action": "edit",
                "resource": DOCS_SCOPED_EDIT_GLOBS[agent_id],
                "effect": "allow",
            }
        )
    permissions.append(
        {"action": "subagent", "resource": "executive", "effect": "deny"}
    )
    permissions.append({"action": "subagent", "resource": agent_id, "effect": "deny"})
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
        self.assertTrue(any("openai" in err for err in policy_errors), policy_errors)
        self.assertTrue(any("vllm" in err for err in policy_errors), policy_errors)

        missing_provider = copy.deepcopy(_make_valid_opencode_config())
        providers = missing_provider["providers"]
        assert isinstance(providers, dict)
        del providers["local-text"]
        provider_errors = validate_opencode_config(missing_provider)
        self.assertTrue(
            any("local-text" in err for err in provider_errors), provider_errors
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

    def test_validate_agent_frontmatter_catches_inverted_edit_order(self) -> None:
        for agent_id, glob_pattern in DOCS_SCOPED_EDIT_GLOBS.items():
            with self.subTest(agent_id=agent_id):
                fm = _make_valid_agent_frontmatter(agent_id)
                fm["permissions"] = [
                    {"action": "edit", "resource": glob_pattern, "effect": "allow"},
                    {"action": "edit", "resource": "*", "effect": "deny"},
                    {"action": "subagent", "resource": "executive", "effect": "deny"},
                    {"action": "subagent", "resource": agent_id, "effect": "deny"},
                ]
                errors = validate_agent_frontmatter(agent_id, fm)
                self.assertTrue(
                    any("before" in err.lower() or "order" in err.lower() for err in errors),
                    f"Expected edit ordering error for {agent_id}, got {errors}",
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


class TestOpencodeRepositoryContracts(unittest.TestCase):
    def test_opencode_json_v2_contract(self) -> None:
        data = json.loads(OPENCODE_CONFIG_PATH.read_text(encoding="utf-8"))
        self.assertIsInstance(data, dict)
        errors = validate_opencode_config(data)
        self.assertEqual(errors, [], f"opencode.json contract violations: {errors}")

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
                self.assertIn(
                    "Tool Usage Instructions (CRITICAL)",
                    text,
                    f"{agent_id}.md missing Tool Usage Instructions (CRITICAL)",
                )
                self.assertIn(
                    "NEEDS_HUMAN_DECISION",
                    text,
                    f"{agent_id}.md missing NEEDS_HUMAN_DECISION escalation contract",
                )
                self.assertNotIn(
                    "subagent_type",
                    text,
                    f"{agent_id}.md contains V1 subagent_type reference",
                )
                self.assertIsNone(
                    V1_SKILL_NAME_PARAM_RE.search(text),
                    f"{agent_id}.md contains V1 skill name: parameter",
                )
                self.assertIsNone(
                    V1_TASK_DISPATCH_RE.search(text),
                    f"{agent_id}.md contains V1 task tool dispatch wording",
                )

    def test_analyst_allows_commits(self) -> None:
        text = (AGENTS_DIR / "analyst.md").read_text(encoding="utf-8")
        self.assertNotIn(
            "do not commit",
            text.lower(),
            "analyst.md must not contain a 'Do not commit' prohibition",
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
                self.assertNotIn(
                    "mode: required",
                    text,
                    f"{skill_id}/SKILL.md contains stale 'mode: required'",
                )
                self.assertNotIn(
                    "subagent_type",
                    text,
                    f"{skill_id}/SKILL.md contains stale 'subagent_type'",
                )
                self.assertIsNone(
                    V1_TASK_DISPATCH_RE.search(text),
                    f"{skill_id}/SKILL.md contains V1 task tool dispatch wording",
                )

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


if __name__ == "__main__":
    unittest.main()
