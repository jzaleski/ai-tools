#!/usr/bin/env python3
"""Offline unit tests for bin/test-model using ephemeral stdlib mock HTTP servers."""

from email.parser import BytesParser
import email.policy
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import hmac
import json
import os
import subprocess
import sys
import threading
import time
import unittest


REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
TEST_MODEL_BIN = os.path.join(REPO_ROOT, "bin", "test-model")


class MockServerState:
    def __init__(
        self,
        *,
        models=None,
        transcription_model="turbo",
        omit_models=False,
        stream_null_choices_and_delta=False,
        expected_api_key="",
    ):
        self.models = models if models is not None else ["jzaleski/medium"]
        self.transcription_model = transcription_model
        self.omit_models = omit_models
        self.stream_null_choices_and_delta = stream_null_choices_and_delta
        self.expected_api_key = expected_api_key
        self.lock = threading.Lock()
        self.requests = []
        self.image_url_requests = 0
        self.max_concurrent_seen = 0
        self._active_requests = 0

    def record(self, method, path, body_json=None, raw_content_type=""):
        with self.lock:
            self.requests.append(
                {
                    "method": method,
                    "path": path,
                    "body": body_json,
                    "content_type": raw_content_type,
                }
            )
            if isinstance(body_json, dict):
                for msg in body_json.get("messages", []):
                    content = msg.get("content")
                    if isinstance(content, list):
                        for part in content:
                            if isinstance(part, dict) and part.get("type") == "image_url":
                                self.image_url_requests += 1
                                return

    def enter_request(self):
        with self.lock:
            self._active_requests += 1
            if self._active_requests > self.max_concurrent_seen:
                self.max_concurrent_seen = self._active_requests

    def exit_request(self):
        with self.lock:
            self._active_requests -= 1


def make_mock_handler(state: MockServerState):
    class MockHandler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, format, *args):
            pass

        def _send_json(self, status, payload):
            raw = json.dumps(payload).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def _check_auth(self, clean_path):
            if not state.expected_api_key or not clean_path.startswith("/v1/"):
                return True
            auth_header = self.headers.get("Authorization", "")
            expected = f"Bearer {state.expected_api_key}"
            if not hmac.compare_digest(auth_header, expected):
                self._send_json(401, {"error": "Unauthorized"})
                return False
            return True

        def do_GET(self):
            clean_path = self.path.split("?")[0]
            state.record("GET", clean_path)
            if not self._check_auth(clean_path):
                return
            if clean_path == "/health":
                self._send_json(
                    200,
                    {
                        "status": "ok",
                        "model": state.transcription_model,
                        "device": "cpu",
                    },
                )
                return

            if clean_path in ("/v1/models", "/models"):
                if state.omit_models:
                    ids = ["unrelated/other-model"]
                else:
                    ids = list(state.models)
                    if state.transcription_model and state.transcription_model not in ids:
                        ids.append(state.transcription_model)
                self._send_json(
                    200,
                    {
                        "object": "list",
                        "data": [
                            {"id": mid, "object": "model", "owned_by": "mock"}
                            for mid in ids
                        ],
                    },
                )
                return

            self._send_json(404, {"error": f"Unknown GET path: {clean_path}"})

        def do_POST(self):
            clean_path = self.path.split("?")[0]
            content_type = self.headers.get("Content-Type", "")
            content_length = int(self.headers.get("Content-Length", "0"))
            raw_body = self.rfile.read(content_length) if content_length > 0 else b""
            if not self._check_auth(clean_path):
                state.record("POST", clean_path, None, content_type)
                return

            if clean_path == "/v1/audio/transcriptions":
                state.record("POST", clean_path, None, content_type)
                if "multipart/form-data" not in content_type:
                    self._send_json(400, {"error": "Expected multipart/form-data"})
                    return
                hdr = f"Content-Type: {content_type}\r\n\r\n".encode("utf-8")
                msg = BytesParser(policy=email.policy.default).parsebytes(hdr + raw_body)
                audio_bytes = b""
                for part in msg.iter_parts():
                    if part.get_param("name", header="content-disposition") == "file":
                        audio_bytes = part.get_payload(decode=True) or b""
                if not audio_bytes.startswith(b"RIFF"):
                    self._send_json(400, {"error": "Uploaded file is not valid WAV"})
                    return
                self._send_json(
                    200,
                    {
                        "text": "mock transcription ok",
                        "language": "en",
                        "duration": 1.0,
                        "segments": [],
                    },
                )
                return

            if clean_path != "/v1/chat/completions":
                state.record("POST", clean_path, None, content_type)
                self._send_json(404, {"error": f"Unknown POST path: {clean_path}"})
                return

            state.enter_request()
            try:
                body = json.loads(raw_body.decode("utf-8"))
                state.record("POST", clean_path, body, content_type)
                model_id = body.get("model", "")
                messages = body.get("messages", [])
                stream = bool(body.get("stream", False))
                response_format = body.get("response_format")
                tools = body.get("tools")

                if stream:
                    chunks = [
                        {
                            "id": "chatcmpl-stream-1",
                            "object": "chat.completion.chunk",
                            "model": model_id,
                            "choices": [
                                {
                                    "index": 0,
                                    "delta": {"role": "assistant", "reasoning_content": "thinking"},
                                    "finish_reason": None,
                                }
                            ],
                        },
                        {
                            "id": "chatcmpl-stream-1",
                            "object": "chat.completion.chunk",
                            "model": model_id,
                            "choices": [
                                {
                                    "index": 0,
                                    "delta": {"content": "stream ok"},
                                    "finish_reason": "stop",
                                }
                            ],
                        },
                    ]
                    if state.stream_null_choices_and_delta:
                        chunks.append(
                            {
                                "id": "chatcmpl-stream-1",
                                "object": "chat.completion.chunk",
                                "model": model_id,
                                "choices": [
                                    {
                                        "index": 0,
                                        "delta": None,
                                        "finish_reason": "stop",
                                    }
                                ],
                            }
                        )
                        chunks.append(
                            {
                                "id": "chatcmpl-stream-1",
                                "object": "chat.completion.chunk",
                                "model": model_id,
                                "choices": None,
                                "usage": {"total_tokens": 12},
                            }
                        )
                    payload_bytes = b"".join(
                        f"data: {json.dumps(c)}\n\n".encode("utf-8") for c in chunks
                    ) + b"data: [DONE]\n\n"
                    self.send_response(200)
                    self.send_header("Content-Type", "text/event-stream")
                    self.send_header("Content-Length", str(len(payload_bytes)))
                    self.end_headers()
                    self.wfile.write(payload_bytes)
                    return

                has_tool_result = any(m.get("role") == "tool" for m in messages)
                if tools and not has_tool_result:
                    tool_name = tools[0]["function"]["name"]
                    self._send_json(
                        200,
                        {
                            "id": "chatcmpl-tool-1",
                            "object": "chat.completion",
                            "model": model_id,
                            "choices": [
                                {
                                    "index": 0,
                                    "message": {
                                        "role": "assistant",
                                        "content": None,
                                        "tool_calls": [
                                            {
                                                "id": "call_mock_1",
                                                "type": "function",
                                                "function": {
                                                    "name": tool_name,
                                                    "arguments": json.dumps({"city": "Paris"}),
                                                },
                                            }
                                        ],
                                    },
                                    "finish_reason": "tool_calls",
                                }
                            ],
                        },
                    )
                    return

                if isinstance(response_format, dict) and response_format.get("type") == "json_object":
                    reply_text = json.dumps({"status": "ok", "count": 2})
                elif has_tool_result:
                    reply_text = "The weather in Paris is 18C and sunny."
                elif len(messages) >= 3:
                    reply_text = "The secret code is ALPHA-742."
                else:
                    # Handle image_url checks, context prompt, concurrent, basic
                    image_urls = []
                    for msg in messages:
                        content = msg.get("content")
                        if isinstance(content, list):
                            for part in content:
                                if isinstance(part, dict) and part.get("type") == "image_url":
                                    image_urls.append(part["image_url"]["url"])
                    if image_urls:
                        for url in image_urls:
                            if not url.startswith("data:image/png;base64,"):
                                self._send_json(400, {"error": "Invalid image_url data URI"})
                                return
                        reply_text = f"Observed {len(image_urls)} PNG image(s)."
                    else:
                        first_content = messages[0].get("content", "") if messages else ""
                        if isinstance(first_content, str) and first_content.startswith("Reply with ok #"):
                            time.sleep(0.05)
                        reply_text = "pong"

                self._send_json(
                    200,
                    {
                        "id": "chatcmpl-1",
                        "object": "chat.completion",
                        "model": model_id,
                        "choices": [
                            {
                                "index": 0,
                                "message": {"role": "assistant", "content": reply_text},
                                "finish_reason": "stop",
                            }
                        ],
                    },
                )
            finally:
                state.exit_request()

    return MockHandler


class RunningMockServer:
    def __init__(self, state: MockServerState):
        self.state = state
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), make_mock_handler(state))
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)

    def __enter__(self):
        self.thread.start()
        return self

    def __exit__(self, exc_type, exc_val, exc_tb):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=2)


class TestModelSmokeCLI(unittest.TestCase):
    def _run_cli(self, *args, env_overrides=None):
        env = os.environ.copy()
        for key in list(env.keys()):
            if key.startswith("TEST_MODEL_"):
                del env[key]
        env.pop("JZALESKI_AI_TOOLS_API_KEY", None)
        if env_overrides:
            env.update(env_overrides)
        return subprocess.run(
            [sys.executable, TEST_MODEL_BIN, *args],
            capture_output=True,
            text=True,
            env=env,
            timeout=30,
        )

    def test_llm_full_multimodal_suite_passes(self):
        state = MockServerState(models=["jzaleski/medium"])
        with RunningMockServer(state) as srv:
            proc = self._run_cli(
                "medium",
                "--url",
                f"http://127.0.0.1:{srv.port}/v1",
                "--json",
            )
        self.assertEqual(proc.returncode, 0, msg=proc.stderr + proc.stdout)
        payload = json.loads(proc.stdout)
        self.assertTrue(payload["ok"])
        self.assertEqual(len(payload["results"]), 1)
        result = payload["results"][0]
        self.assertEqual(result["target"], "medium")
        self.assertEqual(result["model"], "jzaleski/medium")
        checks = {c["name"]: c["status"] for c in result["checks"]}
        self.assertEqual(len(checks), 10)
        for name, status in checks.items():
            self.assertEqual(status, "PASS", msg=f"Expected {name} to PASS, got {status}")
        self.assertEqual(state.image_url_requests, 2)
        image_counts = []
        distinct_image_sets = []
        for req in state.requests:
            if req["method"] == "POST" and isinstance(req["body"], dict):
                urls = []
                for msg in req["body"].get("messages", []):
                    content = msg.get("content")
                    if isinstance(content, list):
                        for part in content:
                            if isinstance(part, dict) and part.get("type") == "image_url":
                                urls.append(part["image_url"]["url"])
                if urls:
                    image_counts.append(len(urls))
                    distinct_image_sets.append(len(set(urls)))
        self.assertEqual(image_counts, [1, 2])
        self.assertEqual(distinct_image_sets, [1, 2])
        self.assertGreaterEqual(state.max_concurrent_seen, 2)

    def test_llm_text_only_skips_vision_checks(self):
        state_med = MockServerState(models=["jzaleski/medium"])
        with RunningMockServer(state_med) as srv:
            proc_med = self._run_cli(
                "medium",
                "--url",
                f"http://127.0.0.1:{srv.port}/v1",
                "--text-only",
                "--json",
            )
        self.assertEqual(proc_med.returncode, 0, msg=proc_med.stderr + proc_med.stdout)
        med_payload = json.loads(proc_med.stdout)
        med_checks = {c["name"]: c["status"] for c in med_payload["results"][0]["checks"]}
        self.assertEqual(med_checks["single_image"], "SKIP")
        self.assertEqual(med_checks["multi_image"], "SKIP")
        self.assertEqual(state_med.image_url_requests, 0)
        for name, status in med_checks.items():
            if name not in ("single_image", "multi_image"):
                self.assertEqual(status, "PASS", msg=f"Expected {name} PASS, got {status}")

        state_txt = MockServerState(models=["jzaleski/text"])
        with RunningMockServer(state_txt) as srv:
            proc_txt = self._run_cli(
                "text",
                "--url",
                f"http://127.0.0.1:{srv.port}/v1",
                "--json",
            )
        self.assertEqual(proc_txt.returncode, 0, msg=proc_txt.stderr + proc_txt.stdout)
        txt_payload = json.loads(proc_txt.stdout)
        txt_checks = {c["name"]: c["status"] for c in txt_payload["results"][0]["checks"]}
        self.assertEqual(txt_checks["single_image"], "SKIP")
        self.assertEqual(txt_checks["multi_image"], "SKIP")
        self.assertEqual(state_txt.image_url_requests, 0)

    def test_transcription_suite_passes(self):
        state = MockServerState(models=[], transcription_model="turbo")
        with RunningMockServer(state) as srv:
            proc = self._run_cli(
                "transcription",
                "--url",
                f"http://127.0.0.1:{srv.port}",
                "--json",
            )
        self.assertEqual(proc.returncode, 0, msg=proc.stderr + proc.stdout)
        payload = json.loads(proc.stdout)
        self.assertTrue(payload["ok"])
        result = payload["results"][0]
        self.assertEqual(result["target"], "transcription")
        self.assertEqual(result["model"], "turbo")
        checks = {c["name"]: c["status"] for c in result["checks"]}
        self.assertEqual(
            checks,
            {
                "health": "PASS",
                "models": "PASS",
                "transcriptions": "PASS",
            },
        )

    def test_all_honors_per_tier_urls(self):
        high_state = MockServerState(models=["jzaleski/high"])
        medium_state = MockServerState(models=["jzaleski/medium"])
        low_state = MockServerState(models=["jzaleski/low"])
        text_state = MockServerState(models=["jzaleski/text"])
        trans_state = MockServerState(models=[], transcription_model="turbo")

        with (
            RunningMockServer(high_state) as s_high,
            RunningMockServer(medium_state) as s_med,
            RunningMockServer(low_state) as s_low,
            RunningMockServer(text_state) as s_txt,
            RunningMockServer(trans_state) as s_trans,
        ):
            proc = self._run_cli(
                "--all",
                "--high-url",
                f"http://127.0.0.1:{s_high.port}/v1",
                "--medium-url",
                f"http://127.0.0.1:{s_med.port}/v1",
                "--low-url",
                f"http://127.0.0.1:{s_low.port}/v1",
                "--text-url",
                f"http://127.0.0.1:{s_txt.port}/v1",
                "--transcription-url",
                f"http://127.0.0.1:{s_trans.port}",
                "--json",
            )
        self.assertEqual(proc.returncode, 0, msg=proc.stderr + proc.stdout)
        payload = json.loads(proc.stdout)
        self.assertTrue(payload["ok"])
        by_target = {r["target"]: r for r in payload["results"]}
        self.assertEqual(
            set(by_target.keys()),
            {"high", "medium", "low", "text", "transcription"},
        )

        for tier, st in (
            ("high", high_state),
            ("medium", medium_state),
            ("low", low_state),
            ("text", text_state),
        ):
            expected_alias = f"jzaleski/{tier}"
            self.assertEqual(by_target[tier]["model"], expected_alias)
            post_models = {
                req["body"]["model"]
                for req in st.requests
                if req["method"] == "POST" and isinstance(req["body"], dict)
            }
            self.assertEqual(post_models, {expected_alias})

        self.assertEqual(by_target["transcription"]["model"], "turbo")
        trans_paths = [req["path"] for req in trans_state.requests]
        self.assertIn("/health", trans_paths)
        self.assertIn("/v1/models", trans_paths)
        self.assertIn("/v1/audio/transcriptions", trans_paths)

    def test_missing_model_in_v1_models_fails(self):
        state = MockServerState(models=["jzaleski/medium"], omit_models=True)
        with RunningMockServer(state) as srv:
            proc = self._run_cli(
                "medium",
                "--url",
                f"http://127.0.0.1:{srv.port}/v1",
                "--json",
            )
        self.assertNotEqual(proc.returncode, 0)
        payload = json.loads(proc.stdout)
        self.assertFalse(payload["ok"])
        checks = {c["name"]: c for c in payload["results"][0]["checks"]}
        self.assertEqual(checks["models"]["status"], "FAIL")

    def test_env_url_fallbacks_model_override_and_human_output(self):
        state = MockServerState(models=["custom/qwen4"])
        with RunningMockServer(state) as srv:
            env = os.environ.copy()
            for key in list(env.keys()):
                if key.startswith("TEST_MODEL_"):
                    del env[key]
            env.pop("JZALESKI_AI_TOOLS_API_KEY", None)
            env["TEST_MODEL_MEDIUM_URL"] = f"http://127.0.0.1:{srv.port}/v1"
            proc = subprocess.run(
                [
                    TEST_MODEL_BIN,
                    "medium",
                    "--model",
                    "custom/qwen4",
                    "--concurrency",
                    "2",
                    "--context-tokens",
                    "512",
                    "--timeout",
                    "10",
                ],
                capture_output=True,
                text=True,
                env=env,
                timeout=30,
            )
        self.assertEqual(proc.returncode, 0, msg=proc.stderr + proc.stdout)
        self.assertIn("[medium] custom/qwen4", proc.stdout)
        self.assertIn("Summary (medium): 10 passed, 0 failed, 0 skipped", proc.stdout)

    def test_streaming_handles_null_choices_and_delta(self):
        state = MockServerState(
            models=["jzaleski/medium"],
            stream_null_choices_and_delta=True,
        )
        with RunningMockServer(state) as srv:
            proc = self._run_cli(
                "medium",
                "--url",
                f"http://127.0.0.1:{srv.port}/v1",
                "--json",
            )
        self.assertEqual(proc.returncode, 0, msg=proc.stderr + proc.stdout)
        payload = json.loads(proc.stdout)
        self.assertTrue(payload["ok"])
        checks = {c["name"]: c["status"] for c in payload["results"][0]["checks"]}
        self.assertEqual(checks["streaming"], "PASS")

    def test_llm_auth_with_env_var(self):
        secret = "test-secret-key-0123456789abcdef"
        state = MockServerState(models=["jzaleski/medium"], expected_api_key=secret)
        with RunningMockServer(state) as srv:
            proc = self._run_cli(
                "medium",
                "--url",
                f"http://127.0.0.1:{srv.port}/v1",
                "--json",
                env_overrides={"JZALESKI_AI_TOOLS_API_KEY": secret},
            )
        self.assertEqual(proc.returncode, 0, msg=proc.stderr + proc.stdout)
        payload = json.loads(proc.stdout)
        self.assertTrue(payload["ok"])
        checks = {c["name"]: c["status"] for c in payload["results"][0]["checks"]}
        self.assertEqual(len(checks), 10)
        for name, status in checks.items():
            self.assertEqual(status, "PASS", msg=f"Expected {name} PASS, got {status}")

    def test_llm_auth_with_cli_flag_overrides_env(self):
        cli_secret = "cli-override-key-0123456789abcdef"
        state = MockServerState(models=["jzaleski/medium"], expected_api_key=cli_secret)
        with RunningMockServer(state) as srv:
            proc = self._run_cli(
                "medium",
                "--url",
                f"http://127.0.0.1:{srv.port}/v1",
                "--api-key",
                cli_secret,
                "--json",
                env_overrides={"JZALESKI_AI_TOOLS_API_KEY": "wrong-env-key-0000000000000000"},
            )
        self.assertEqual(proc.returncode, 0, msg=proc.stderr + proc.stdout)
        payload = json.loads(proc.stdout)
        self.assertTrue(payload["ok"])
        checks = {c["name"]: c["status"] for c in payload["results"][0]["checks"]}
        self.assertEqual(len(checks), 10)
        for name, status in checks.items():
            self.assertEqual(status, "PASS", msg=f"Expected {name} PASS, got {status}")

    def test_llm_auth_missing_or_wrong_key_fails(self):
        secret = "expected-secret-key-1234567890abcd"
        state = MockServerState(models=["jzaleski/medium"], expected_api_key=secret)
        with RunningMockServer(state) as srv:
            proc_missing = self._run_cli(
                "medium",
                "--url",
                f"http://127.0.0.1:{srv.port}/v1",
                "--json",
            )
            proc_wrong = self._run_cli(
                "medium",
                "--url",
                f"http://127.0.0.1:{srv.port}/v1",
                "--api-key",
                "wrong-secret-key",
                "--json",
            )
        self.assertNotEqual(proc_missing.returncode, 0)
        missing_payload = json.loads(proc_missing.stdout)
        self.assertFalse(missing_payload["ok"])
        for chk in missing_payload["results"][0]["checks"]:
            self.assertEqual(chk["status"], "FAIL", msg=f"Expected {chk['name']} FAIL")
            self.assertIn("HTTP 401", chk["detail"])

        self.assertNotEqual(proc_wrong.returncode, 0)
        wrong_payload = json.loads(proc_wrong.stdout)
        self.assertFalse(wrong_payload["ok"])
        for chk in wrong_payload["results"][0]["checks"]:
            self.assertEqual(chk["status"], "FAIL", msg=f"Expected {chk['name']} FAIL")
            self.assertIn("HTTP 401", chk["detail"])

    def test_transcription_auth_with_env_var(self):
        secret = "trans-secret-key-0123456789abcdef"
        state = MockServerState(
            models=[],
            transcription_model="turbo",
            expected_api_key=secret,
        )
        with RunningMockServer(state) as srv:
            proc_ok = self._run_cli(
                "transcription",
                "--url",
                f"http://127.0.0.1:{srv.port}",
                "--json",
                env_overrides={"JZALESKI_AI_TOOLS_API_KEY": secret},
            )
            proc_missing = self._run_cli(
                "transcription",
                "--url",
                f"http://127.0.0.1:{srv.port}",
                "--json",
            )
        self.assertEqual(proc_ok.returncode, 0, msg=proc_ok.stderr + proc_ok.stdout)
        ok_payload = json.loads(proc_ok.stdout)
        self.assertTrue(ok_payload["ok"])
        ok_checks = {c["name"]: c["status"] for c in ok_payload["results"][0]["checks"]}
        self.assertEqual(
            ok_checks,
            {"health": "PASS", "models": "PASS", "transcriptions": "PASS"},
        )

        self.assertNotEqual(proc_missing.returncode, 0)
        missing_payload = json.loads(proc_missing.stdout)
        self.assertFalse(missing_payload["ok"])
        missing_checks = {c["name"]: c for c in missing_payload["results"][0]["checks"]}
        self.assertEqual(missing_checks["health"]["status"], "PASS")
        self.assertEqual(missing_checks["models"]["status"], "FAIL")
        self.assertIn("HTTP 401", missing_checks["models"]["detail"])
        self.assertEqual(missing_checks["transcriptions"]["status"], "FAIL")
        self.assertIn("HTTP 401", missing_checks["transcriptions"]["detail"])


if __name__ == "__main__":
    unittest.main()
