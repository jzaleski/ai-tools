import io
import json
import os
import socket
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from unittest.mock import MagicMock, patch

# Ensure repository root is in sys.path
repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if repo_root not in sys.path:
    sys.path.insert(0, repo_root)

import lib.whisper_server as ws


class TestWhisperServerArgs(unittest.TestCase):
    def test_parse_args_defaults(self):
        with patch.object(sys, "argv", ["whisper_server.py"]):
            with patch.dict(os.environ, {}, clear=True):
                args = ws.parse_args()
                self.assertEqual(args.host, "127.0.0.1")
                self.assertEqual(args.port, 8765)
                self.assertEqual(args.model, "turbo")
                self.assertEqual(args.api_key, "")

    def test_parse_args_env_overrides(self):
        env = {
            "HOST": "0.0.0.0",
            "PORT": "8766",
            "MODEL": "base",
            "DEVICE": "cpu",
            "JZALESKI_AI_TOOLS_API_KEY": "env-secret-key-1234567890abcdef12",
        }
        with patch.object(sys, "argv", ["whisper_server.py"]):
            with patch.dict(os.environ, env, clear=True):
                args = ws.parse_args()
                self.assertEqual(args.host, "0.0.0.0")
                self.assertEqual(args.port, 8766)
                self.assertEqual(args.model, "base")
                self.assertEqual(args.device, "cpu")
                self.assertEqual(args.api_key, "env-secret-key-1234567890abcdef12")

    def test_parse_args_cli_overrides(self):
        cli = [
            "whisper_server.py",
            "--host",
            "10.0.0.1",
            "--port",
            "8770",
            "--model",
            "small",
            "--device",
            "cuda:1",
            "--api-key",
            "cli-secret-key-1234567890abcdef12",
        ]
        env = {"JZALESKI_AI_TOOLS_API_KEY": "env-secret-key-should-be-overridden"}
        with patch.object(sys, "argv", cli):
            with patch.dict(os.environ, env, clear=True):
                args = ws.parse_args()
                self.assertEqual(args.host, "10.0.0.1")
                self.assertEqual(args.port, 8770)
                self.assertEqual(args.model, "small")
                self.assertEqual(args.device, "cuda:1")
                self.assertEqual(args.api_key, "cli-secret-key-1234567890abcdef12")

    def test_parse_args_general_env_fallback(self):
        env = {
            "HOST": "0.0.0.0",
            "PORT": "9000",
        }
        with patch.object(sys, "argv", ["whisper_server.py"]):
            with patch.dict(os.environ, env, clear=True):
                args = ws.parse_args()
                self.assertEqual(args.host, "0.0.0.0")
                self.assertEqual(args.port, 9000)

    def test_parse_args_short_flags(self):
        cli = [
            "whisper_server.py",
            "-H",
            "192.168.1.100",
            "-p",
            "8999",
            "-m",
            "medium",
            "-d",
            "cpu",
        ]
        with patch.object(sys, "argv", cli):
            with patch.dict(os.environ, {}, clear=True):
                args = ws.parse_args()
                self.assertEqual(args.host, "192.168.1.100")
                self.assertEqual(args.port, 8999)
                self.assertEqual(args.model, "medium")
                self.assertEqual(args.device, "cpu")

    def test_parse_args_device_auto_resolves_to_detected_device(self):
        cli = ["whisper_server.py", "--device", "auto"]
        with patch.object(sys, "argv", cli):
            with patch.dict(os.environ, {}, clear=True):
                with patch.object(ws.torch.cuda, "is_available", return_value=True):
                    args = ws.parse_args()
                    self.assertEqual(args.device, "cuda")

    def test_parse_args_device_short_flag_auto_resolves(self):
        cli = ["whisper_server.py", "-d", "auto"]
        with patch.object(sys, "argv", cli):
            with patch.dict(os.environ, {}, clear=True):
                with patch.object(ws.torch.cuda, "is_available", return_value=False):
                    with patch.object(
                        ws.torch.backends.mps, "is_available", return_value=True
                    ):
                        args = ws.parse_args()
                        self.assertEqual(args.device, "mps")


class TestGetDefaultDevice(unittest.TestCase):
    def test_cuda_available_returns_cuda(self):
        with patch.dict(os.environ, {}, clear=True):
            with patch.object(ws.torch.cuda, "is_available", return_value=True):
                self.assertEqual(ws.get_default_device(), "cuda")

    def test_mps_available_returns_mps_when_cuda_unavailable(self):
        with patch.dict(os.environ, {}, clear=True):
            with patch.object(ws.torch.cuda, "is_available", return_value=False):
                with patch.object(
                    ws.torch.backends.mps, "is_available", return_value=True
                ):
                    self.assertEqual(ws.get_default_device(), "mps")

    def test_cpu_fallback_when_neither_cuda_nor_mps(self):
        with patch.dict(os.environ, {}, clear=True):
            with patch.object(ws.torch.cuda, "is_available", return_value=False):
                with patch.object(
                    ws.torch.backends.mps, "is_available", return_value=False
                ):
                    self.assertEqual(ws.get_default_device(), "cpu")

    def test_env_var_overrides_detection(self):
        with patch.dict(os.environ, {"DEVICE": "cpu"}, clear=True):
            with patch.object(ws.torch.cuda, "is_available", return_value=True):
                self.assertEqual(ws.get_default_device(), "cpu")

        with patch.dict(os.environ, {"DEVICE": "mps"}, clear=True):
            with patch.object(ws.torch.cuda, "is_available", return_value=True):
                self.assertEqual(ws.get_default_device(), "mps")

    def test_resolve_device_auto_and_empty(self):
        with patch.dict(os.environ, {}, clear=True):
            with patch.object(ws.torch.cuda, "is_available", return_value=False):
                with patch.object(
                    ws.torch.backends.mps, "is_available", return_value=True
                ):
                    self.assertEqual(ws.resolve_device("auto"), "mps")
                    self.assertEqual(ws.resolve_device("AUTO"), "mps")
                    self.assertEqual(ws.resolve_device(""), "mps")
                    self.assertEqual(ws.resolve_device(None), "mps")

    def test_resolve_device_explicit(self):
        self.assertEqual(ws.resolve_device("cpu"), "cpu")
        self.assertEqual(ws.resolve_device("cuda:0"), "cuda:0")


class TestWhisperRequestHandler(unittest.TestCase):
    def setUp(self):
        self._orig_api_key = getattr(ws, "current_api_key", "")
        ws.current_api_key = ""

    def tearDown(self):
        ws.current_api_key = self._orig_api_key

    def test_health_check_payload(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/health"
        ws.current_model_name = "turbo"
        ws.current_device = "cpu"
        ws.model = MagicMock()

        ws.WhisperRequestHandler.do_GET(handler)
        handler.send_json_response.assert_called_once()
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 200)
        self.assertEqual(data["status"], "ok")
        self.assertEqual(data["model"], "turbo")
        self.assertEqual(data["device"], "cpu")
        self.assertIn("cuda_available", data)
        self.assertIn("mps_available", data)

    def test_models_payload(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/models"
        ws.current_model_name = "turbo"

        ws.WhisperRequestHandler.do_GET(handler)
        handler.send_json_response.assert_called_once()
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 200)
        self.assertEqual(data["object"], "list")
        self.assertEqual(len(data["data"]), 1)
        self.assertEqual(data["data"][0]["id"], "turbo")
        self.assertEqual(data["data"][0]["object"], "model")

    def test_unknown_get_endpoint_returns_404(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/unknown"

        ws.WhisperRequestHandler.do_GET(handler)
        handler.send_json_response.assert_called_once()
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 404)
        self.assertIn("error", data)


class TestWhisperTranscriptionHandling(unittest.TestCase):
    def setUp(self):
        self._orig_api_key = getattr(ws, "current_api_key", "")
        ws.current_api_key = ""

    def tearDown(self):
        ws.current_api_key = self._orig_api_key

    def test_do_post_unknown_endpoint(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/unknown"

        ws.WhisperRequestHandler.do_POST(handler)
        handler.send_json_response.assert_called_once()
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 404)
        self.assertIn("error", data)

    def test_do_post_invalid_content_length(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/audio/transcriptions"
        handler.headers = {
            "Content-Type": "application/json",
            "Content-Length": "invalid",
        }

        ws.WhisperRequestHandler.do_POST(handler)
        handler.send_json_response.assert_called_once()
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 400)
        self.assertIn("error", data)

    def test_do_post_content_length_zero_or_negative(self):
        for cl_val in ["0", "-5"]:
            handler = MagicMock(spec=ws.WhisperRequestHandler)
            handler.path = "/v1/audio/transcriptions"
            handler.headers = {
                "Content-Type": "application/json",
                "Content-Length": cl_val,
            }

            ws.WhisperRequestHandler.do_POST(handler)
            handler.send_json_response.assert_called_once()
            status_code, data = handler.send_json_response.call_args[0]
            self.assertEqual(status_code, 400)
            self.assertIn("error", data)

    def test_do_post_unsupported_content_type(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/audio/transcriptions"
        handler.headers = {
            "Content-Type": "text/plain",
            "Content-Length": "10",
        }
        handler.rfile = io.BytesIO(b"0123456789")

        ws.WhisperRequestHandler.do_POST(handler)
        handler.send_json_response.assert_called_once()
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 400)
        self.assertIn("Unsupported Content-Type", data["error"])

    def test_do_post_no_audio_file_provided(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/audio/transcriptions"
        body = json.dumps({"foo": "bar"}).encode("utf-8")
        handler.headers = {
            "Content-Type": "application/json",
            "Content-Length": str(len(body)),
        }
        handler.rfile = io.BytesIO(body)

        ws.WhisperRequestHandler.do_POST(handler)
        handler.send_json_response.assert_called_once()
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 400)
        self.assertIn("No valid audio file provided", data["error"])

    def test_do_post_temp_files_cleaned_up_on_error(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/audio/transcriptions"
        boundary = "----WebKitFormBoundaryTest123"
        body = (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="file"; filename="test.m4a"\r\n'
            f"Content-Type: audio/m4a\r\n\r\n"
            f"dummy audio data\r\n"
            f"--{boundary}--\r\n"
        ).encode("utf-8")
        handler.headers = {
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Content-Length": str(len(body)),
        }
        handler.rfile = io.BytesIO(body)

        mock_model = MagicMock()
        mock_model.transcribe.side_effect = RuntimeError("transcription failed")
        ws.model = mock_model

        created_files = []
        original_named_temp_file = ws.tempfile.NamedTemporaryFile

        def tracking_temp_file(*args, **kwargs):
            tmp = original_named_temp_file(*args, **kwargs)
            created_files.append(tmp.name)
            return tmp

        with patch("tempfile.NamedTemporaryFile", side_effect=tracking_temp_file):
            with patch("sys.stderr"):
                ws.WhisperRequestHandler.do_POST(handler)

        self.assertTrue(len(created_files) > 0)
        for created_file in created_files:
            self.assertFalse(
                os.path.exists(created_file),
                f"File {created_file} was not cleaned up",
            )
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 500)
        self.assertIn("error", data)

    def test_do_post_audio_load_error_returns_status_400(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/audio/transcriptions"
        boundary = "----WebKitFormBoundaryAudioLoadErr"
        body = (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="file"; filename="test.mp4"\r\n'
            f"Content-Type: video/mp4\r\n\r\n"
            f"dummy video data\r\n"
            f"--{boundary}--\r\n"
        ).encode("utf-8")
        handler.headers = {
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Content-Length": str(len(body)),
        }
        handler.rfile = io.BytesIO(body)

        mock_model = MagicMock()
        mock_model.transcribe.side_effect = RuntimeError(
            "Failed to load audio: ffmpeg ... Output file does not contain any stream"
        )
        ws.model = mock_model

        with patch("sys.stderr"):
            ws.WhisperRequestHandler.do_POST(handler)

        handler.send_json_response.assert_called_once()
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 400)
        self.assertIn("Failed to load audio", data["error"])

    def test_do_post_successful_transcription_logs_elapsed(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/audio/transcriptions"
        boundary = "----WebKitFormBoundaryTest456"
        body = (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="file"; filename="test.m4a"\r\n'
            f"Content-Type: audio/m4a\r\n\r\n"
            f"dummy audio data\r\n"
            f"--{boundary}--\r\n"
        ).encode("utf-8")
        handler.headers = {
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Content-Length": str(len(body)),
        }
        handler.rfile = io.BytesIO(body)

        mock_model = MagicMock()
        mock_model.transcribe.return_value = {
            "text": "Hello world",
            "language": "en",
            "segments": [
                {
                    "id": 0,
                    "start": 0.0,
                    "end": 1.5,
                    "text": "Hello world",
                    "avg_logprob": -0.2,
                }
            ],
        }
        ws.model = mock_model

        ws.WhisperRequestHandler.do_POST(handler)

        handler.send_json_response.assert_called_once()
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 200)
        self.assertEqual(data["text"], "Hello world")
        self.assertEqual(data["language"], "en")
        self.assertEqual(data["duration"], 1.5)
        self.assertEqual(len(data["segments"]), 1)
        handler.log_message.assert_called_once()
        log_fmt = handler.log_message.call_args[0][0]
        self.assertIn("Transcription completed in", log_fmt)

    def test_do_post_cpu_disables_fp16(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/audio/transcriptions"
        boundary = "----WebKitFormBoundaryCpuTest"
        body = (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="file"; filename="test.m4a"\r\n'
            f"Content-Type: audio/m4a\r\n\r\n"
            f"dummy audio data\r\n"
            f"--{boundary}--\r\n"
        ).encode("utf-8")
        handler.headers = {
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Content-Length": str(len(body)),
        }
        handler.rfile = io.BytesIO(body)

        ws.current_device = "cpu"
        mock_model = MagicMock()
        mock_model.device = ws.torch.device("cpu")
        mock_model.transcribe.return_value = {"text": "cpu test", "segments": []}
        ws.model = mock_model

        ws.WhisperRequestHandler.do_POST(handler)
        self.assertEqual(mock_model.transcribe.call_args[1].get("fp16"), False)

    def test_do_post_non_cpu_keeps_default_fp16(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/audio/transcriptions"
        boundary = "----WebKitFormBoundaryMpsTest"
        body = (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="file"; filename="test.m4a"\r\n'
            f"Content-Type: audio/m4a\r\n\r\n"
            f"dummy audio data\r\n"
            f"--{boundary}--\r\n"
        ).encode("utf-8")
        handler.headers = {
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Content-Length": str(len(body)),
        }
        handler.rfile = io.BytesIO(body)

        ws.current_device = "mps"
        mock_model = MagicMock()
        mock_model.device = ws.torch.device("mps:0")
        mock_model.transcribe.return_value = {"text": "mps test", "segments": []}
        ws.model = mock_model

        ws.WhisperRequestHandler.do_POST(handler)
        self.assertNotIn("fp16", mock_model.transcribe.call_args[1])

    def test_do_post_json_local_path_transcription(self):
        with tempfile.NamedTemporaryFile(suffix=".m4a", delete=False) as tmp_audio:
            tmp_audio.write(b"dummy local audio")
            local_path = tmp_audio.name

        try:
            handler = MagicMock(spec=ws.WhisperRequestHandler)
            handler.path = "/v1/audio/transcriptions"
            body = json.dumps({"path": local_path, "language": "es"}).encode("utf-8")
            handler.headers = {
                "Content-Type": "application/json",
                "Content-Length": str(len(body)),
            }
            handler.rfile = io.BytesIO(body)

            mock_model = MagicMock()
            mock_model.transcribe.return_value = {
                "text": "Hola mundo",
                "language": "es",
                "segments": [
                    {
                        "id": 0,
                        "start": 0.0,
                        "end": 2.0,
                        "text": "Hola mundo",
                        "avg_logprob": -0.1,
                    }
                ],
            }
            ws.model = mock_model

            ws.WhisperRequestHandler.do_POST(handler)

            handler.send_json_response.assert_called_once()
            status_code, data = handler.send_json_response.call_args[0]
            self.assertEqual(status_code, 200)
            self.assertEqual(data["text"], "Hola mundo")
            self.assertEqual(data["language"], "es")
            self.assertEqual(mock_model.transcribe.call_args[1].get("language"), "es")
            self.assertEqual(
                mock_model.transcribe.call_args[1].get("audio"), local_path
            )
        finally:
            if os.path.exists(local_path):
                os.remove(local_path)

    def test_do_post_multipart_word_timestamps_granularity(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/audio/transcriptions"
        boundary = "----WebKitFormBoundaryWordTs"
        body = (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="file"; filename="test.wav"\r\n'
            f"Content-Type: audio/wav\r\n\r\n"
            f"dummy audio data\r\n"
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="response_format"\r\n\r\n'
            f"verbose_json\r\n"
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="timestamp_granularities[]"\r\n\r\n'
            f"word\r\n"
            f"--{boundary}--\r\n"
        ).encode("utf-8")
        handler.headers = {
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Content-Length": str(len(body)),
        }
        handler.rfile = io.BytesIO(body)

        ws.current_device = "cuda"
        mock_model = MagicMock()
        mock_model.device = ws.torch.device("cuda")
        mock_model.transcribe.return_value = {
            "text": "Hello world",
            "language": "en",
            "segments": [
                {
                    "id": 0,
                    "start": 0.0,
                    "end": 1.2,
                    "text": " Hello world",
                    "avg_logprob": -0.15,
                    "words": [
                        {"word": " Hello", "start": 0.0, "end": 0.5, "probability": 0.98},
                        {"word": " world", "start": 0.6, "end": 1.2, "probability": 0.95},
                    ],
                }
            ],
        }
        ws.model = mock_model

        ws.WhisperRequestHandler.do_POST(handler)

        self.assertTrue(mock_model.transcribe.call_args[1].get("word_timestamps"))
        status_code, data = handler.send_json_response.call_args[0]
        self.assertEqual(status_code, 200)
        self.assertEqual(len(data["segments"]), 1)
        self.assertEqual(len(data["segments"][0]["words"]), 2)
        self.assertEqual(data["segments"][0]["words"][0]["word"], "Hello")
        self.assertEqual(data["segments"][0]["words"][0]["start"], 0.0)
        self.assertEqual(data["segments"][0]["words"][0]["end"], 0.5)
        self.assertAlmostEqual(data["segments"][0]["words"][0]["probability"], 0.98)
        self.assertEqual(len(data["words"]), 2)
        self.assertEqual(data["words"][1]["word"], "world")

    def test_do_post_json_word_timestamps_flag(self):
        with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp_audio:
            tmp_audio.write(b"dummy local audio")
            local_path = tmp_audio.name

        try:
            handler = MagicMock(spec=ws.WhisperRequestHandler)
            handler.path = "/v1/audio/transcriptions"
            body = json.dumps({"path": local_path, "word_timestamps": True}).encode("utf-8")
            handler.headers = {
                "Content-Type": "application/json",
                "Content-Length": str(len(body)),
            }
            handler.rfile = io.BytesIO(body)

            ws.current_device = "cuda"
            mock_model = MagicMock()
            mock_model.device = ws.torch.device("cuda")
            mock_model.transcribe.return_value = {
                "text": "Stop now",
                "language": "en",
                "segments": [
                    {
                        "id": 0,
                        "start": 1.0,
                        "end": 1.8,
                        "text": "Stop now",
                        "avg_logprob": -0.1,
                        "words": [
                            {"word": "Stop", "start": 1.0, "end": 1.4, "probability": 0.99},
                            {"word": " now", "start": 1.4, "end": 1.8, "probability": 0.97},
                        ],
                    }
                ],
            }
            ws.model = mock_model

            ws.WhisperRequestHandler.do_POST(handler)

            self.assertTrue(mock_model.transcribe.call_args[1].get("word_timestamps"))
            status_code, data = handler.send_json_response.call_args[0]
            self.assertEqual(status_code, 200)
            self.assertEqual(len(data["words"]), 2)
            self.assertEqual(data["segments"][0]["words"][1]["word"], "now")
        finally:
            if os.path.exists(local_path):
                os.remove(local_path)


class TestParseHosts(unittest.TestCase):
    def test_parse_hosts_single_ipv4(self):
        self.assertEqual(ws.parse_hosts("127.0.0.1"), ["127.0.0.1"])

    def test_parse_hosts_comma_separated_dual_stack(self):
        self.assertEqual(ws.parse_hosts("0.0.0.0,::"), ["0.0.0.0", "::"])

    def test_parse_hosts_with_whitespace_and_brackets(self):
        self.assertEqual(ws.parse_hosts(" 0.0.0.0 , [::] "), ["0.0.0.0", "::"])

    def test_parse_hosts_empty_and_default(self):
        self.assertEqual(ws.parse_hosts(""), ["127.0.0.1"])
        self.assertEqual(ws.parse_hosts(None), ["127.0.0.1"])
        self.assertEqual(ws.parse_hosts(" , "), ["127.0.0.1"])

    def test_parse_hosts_deduplicate(self):
        self.assertEqual(ws.parse_hosts("0.0.0.0, 0.0.0.0"), ["0.0.0.0"])


class TestMultiHostThreadingHTTPServer(unittest.TestCase):
    def setUp(self):
        self._orig_api_key = getattr(ws, "current_api_key", "")
        ws.current_api_key = ""

    def tearDown(self):
        ws.current_api_key = self._orig_api_key

    def test_dual_stack_binding_and_request_handling(self):
        # Find an open port
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        sock.close()

        ws.current_model_name = "test-model"
        ws.current_device = "cpu"

        server = ws.MultiHostThreadingHTTPServer(["127.0.0.1", "::1"], port, ws.WhisperRequestHandler)
        t = threading.Thread(target=server.serve_forever, daemon=True)
        t.start()
        time.sleep(0.05)

        try:
            # Query via IPv4
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=2) as resp:
                self.assertEqual(resp.status, 200)
                data = json.loads(resp.read().decode("utf-8"))
                self.assertEqual(data["status"], "ok")
                self.assertEqual(data["model"], "test-model")

            # Query via IPv6
            with urllib.request.urlopen(f"http://[::1]:{port}/health", timeout=2) as resp:
                self.assertEqual(resp.status, 200)
                data = json.loads(resp.read().decode("utf-8"))
                self.assertEqual(data["status"], "ok")
                self.assertEqual(data["model"], "test-model")
        finally:
            server.shutdown()
            server.server_close()
            t.join(timeout=2)


class TestWhisperAuth(unittest.TestCase):
    API_KEY = "secret-key-1234567890abcdef12345678"

    def setUp(self):
        self._orig_api_key = getattr(ws, "current_api_key", "")
        self._orig_model = ws.model
        self._orig_model_name = ws.current_model_name
        self._orig_device = ws.current_device
        ws.current_api_key = self.API_KEY
        ws.current_model_name = "turbo"
        ws.current_device = "cpu"

    def tearDown(self):
        ws.current_api_key = self._orig_api_key
        ws.model = self._orig_model
        ws.current_model_name = self._orig_model_name
        ws.current_device = self._orig_device

    def _start_server(self):
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        sock.close()
        server = ws.MultiHostThreadingHTTPServer(["127.0.0.1"], port, ws.WhisperRequestHandler)
        t = threading.Thread(target=server.serve_forever, daemon=True)
        t.start()
        time.sleep(0.05)
        return server, port, t

    def _request(self, url, *, method="GET", headers=None, data=None):
        req = urllib.request.Request(url, data=data, headers=headers or {}, method=method)
        try:
            with urllib.request.urlopen(req, timeout=2) as resp:
                return resp.status, json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            return exc.code, json.loads(exc.read().decode("utf-8"))

    def test_health_endpoints_open_when_auth_enabled(self):
        server, port, t = self._start_server()
        try:
            for path in ("/health", "/", "/healthz"):
                status, data = self._request(f"http://127.0.0.1:{port}{path}")
                self.assertEqual(status, 200, msg=f"Expected 200 on {path}")
                self.assertEqual(data["status"], "ok")
        finally:
            server.shutdown()
            server.server_close()
            t.join(timeout=2)

    def test_models_requires_valid_bearer_token(self):
        server, port, t = self._start_server()
        try:
            for path in ("/v1/models", "/models"):
                status, data = self._request(f"http://127.0.0.1:{port}{path}")
                self.assertEqual(status, 401, msg=f"Expected 401 on unauth {path}")
                self.assertEqual(data, {"error": "Unauthorized"})

            for bad_header in (
                "Bearer wrong-key",
                f"Basic {self.API_KEY}",
                self.API_KEY,
                "Bearer ",
            ):
                status, data = self._request(
                    f"http://127.0.0.1:{port}/v1/models",
                    headers={"Authorization": bad_header},
                )
                self.assertEqual(status, 401, msg=f"Expected 401 for {bad_header!r}")
                self.assertEqual(data, {"error": "Unauthorized"})

            for path in ("/v1/models", "/models"):
                status, data = self._request(
                    f"http://127.0.0.1:{port}{path}",
                    headers={"Authorization": f"Bearer {self.API_KEY}"},
                )
                self.assertEqual(status, 200, msg=f"Expected 200 on authed {path}")
                self.assertEqual(data["data"][0]["id"], "turbo")
        finally:
            server.shutdown()
            server.server_close()
            t.join(timeout=2)

    def test_post_transcriptions_requires_valid_bearer_token(self):
        mock_model = MagicMock()
        mock_model.device = ws.torch.device("cpu")
        mock_model.transcribe.return_value = {"text": "authed ok", "language": "en", "segments": []}
        ws.model = mock_model

        with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp_audio:
            tmp_audio.write(b"dummy audio")
            local_path = tmp_audio.name

        server, port, t = self._start_server()
        try:
            payload = json.dumps({"path": local_path}).encode("utf-8")

            # Missing Authorization header -> 401, model not invoked
            status, data = self._request(
                f"http://127.0.0.1:{port}/v1/audio/transcriptions",
                method="POST",
                headers={"Content-Type": "application/json"},
                data=payload,
            )
            self.assertEqual(status, 401)
            self.assertEqual(data, {"error": "Unauthorized"})
            mock_model.transcribe.assert_not_called()

            # Wrong Bearer token -> 401, model not invoked
            status, data = self._request(
                f"http://127.0.0.1:{port}/v1/audio/transcriptions",
                method="POST",
                headers={
                    "Content-Type": "application/json",
                    "Authorization": "Bearer wrong-token",
                },
                data=payload,
            )
            self.assertEqual(status, 401)
            self.assertEqual(data, {"error": "Unauthorized"})
            mock_model.transcribe.assert_not_called()

            # Valid Bearer token -> 200
            status, data = self._request(
                f"http://127.0.0.1:{port}/v1/audio/transcriptions",
                method="POST",
                headers={
                    "Content-Type": "application/json",
                    "Authorization": f"Bearer {self.API_KEY}",
                },
                data=payload,
            )
            self.assertEqual(status, 200)
            self.assertEqual(data["text"], "authed ok")
            mock_model.transcribe.assert_called_once()
        finally:
            server.shutdown()
            server.server_close()
            t.join(timeout=2)
            if os.path.exists(local_path):
                os.remove(local_path)

    def test_post_unauthorized_returns_401_before_reading_body(self):
        handler = MagicMock(spec=ws.WhisperRequestHandler)
        handler.path = "/v1/audio/transcriptions"
        handler.headers = {
            "Content-Type": "application/json",
            "Content-Length": "1024",
        }
        handler.rfile = MagicMock()
        handler._is_authorized.side_effect = lambda: ws.WhisperRequestHandler._is_authorized(handler)

        ws.WhisperRequestHandler.do_POST(handler)

        handler.rfile.read.assert_not_called()
        handler.send_json_response.assert_called_once_with(401, {"error": "Unauthorized"})

    def test_main_sets_current_api_key(self):
        mock_server = MagicMock()
        mock_server.serve_forever.side_effect = KeyboardInterrupt
        with (
            patch.object(sys, "argv", ["whisper_server.py", "--api-key", self.API_KEY]),
            patch.object(ws.whisper, "load_model", return_value=MagicMock()),
            patch.object(ws, "MultiHostThreadingHTTPServer", return_value=mock_server),
            patch.object(ws.signal, "signal"),
            patch("builtins.print"),
        ):
            ws.current_api_key = ""
            try:
                ws.main()
            except KeyboardInterrupt:
                pass
            self.assertEqual(ws.current_api_key, self.API_KEY)


if __name__ == "__main__":
    unittest.main()
