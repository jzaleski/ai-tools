#!/usr/bin/env python3
"""
Lightweight persistent Whisper HTTP server.
Loads the Whisper model into GPU/CPU memory once and serves OpenAI-compatible
audio transcription requests at /v1/audio/transcriptions.
"""

import argparse
from email.parser import BytesParser
import email.policy
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import queue
import selectors
import signal
import socket
import sys
import tempfile
import threading
import time

try:
    import torch
    import whisper
except ImportError as e:
    sys.stderr.write(f"Error importing dependencies: {e}\n")
    sys.stderr.write(
        "Please run this server within the project's virtual environment (.venv).\n"
    )
    sys.exit(1)


model = None
model_lock = threading.Lock()
model_pool = None
current_model_name = ""
current_device = ""
current_workers = 1


def get_default_device() -> str:
    device_env = os.getenv("DEVICE", "").strip().lower()
    if device_env and device_env != "auto":
        return device_env
    if torch.cuda.is_available():
        return "cuda"
    if hasattr(torch.backends, "mps") and torch.backends.mps.is_available():
        return "mps"
    return "cpu"


def resolve_device(device: str | None = None) -> str:
    device_str = (device or "").strip().lower()
    if not device_str or device_str == "auto":
        return get_default_device()
    return device_str


def resolve_worker_device(
    base_device: str, worker_index: int, total_workers: int, cuda_device_count: int
) -> str:
    if base_device == "cuda" and total_workers > 1 and cuda_device_count > 1:
        return f"cuda:{worker_index % cuda_device_count}"
    return base_device


def parse_hosts(host_str: str | None) -> list[str]:
    if not host_str:
        return ["127.0.0.1"]
    hosts = []
    for h in host_str.split(","):
        cleaned = h.strip().strip("[]")
        if cleaned and cleaned not in hosts:
            hosts.append(cleaned)
    return hosts or ["127.0.0.1"]


def parse_args():
    parser = argparse.ArgumentParser(
        description="Persistent Whisper HTTP transcription server"
    )
    parser.add_argument(
        "-H",
        "--host",
        default=os.getenv("HOST") or "127.0.0.1",
        help="Host(s) to bind to, comma-separated (default: 127.0.0.1 or HOST)",
    )
    parser.add_argument(
        "-p",
        "--port",
        type=int,
        default=int(os.getenv("PORT") or "8765"),
        help="Port to listen on (default: 8765 or PORT)",
    )
    parser.add_argument(
        "-m",
        "--model",
        default=os.getenv("MODEL") or "turbo",
        help="Whisper model name (default: turbo or MODEL)",
    )
    parser.add_argument(
        "-d",
        "--device",
        default=get_default_device(),
        help="Inference device (cuda, mps, cpu, etc.; default: auto or DEVICE)",
    )
    parser.add_argument(
        "--workers",
        type=int,
        default=max(1, int(os.getenv("WHISPER_WORKERS") or "1")),
        help="Number of concurrent Whisper model instances (default: 1 or WHISPER_WORKERS)",
    )
    args = parser.parse_args()
    args.device = resolve_device(args.device)
    args.workers = max(1, int(args.workers))
    return args


class WhisperRequestHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        # Override to format log messages cleanly
        sys.stdout.write(
            f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] {self.address_string()} - {format % args}\n"
        )
        sys.stdout.flush()

    def send_json_response(self, status_code: int, data: dict):
        body = json.dumps(data).encode("utf-8")
        self.send_response(status_code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        clean_path = self.path.split("?")[0]
        if clean_path in ("/health", "/", "/healthz"):
            self.send_json_response(
                200,
                {
                    "status": "ok",
                    "model": current_model_name,
                    "device": current_device,
                    "workers": current_workers,
                    "cuda_available": torch.cuda.is_available(),
                    "mps_available": (
                        hasattr(torch.backends, "mps")
                        and torch.backends.mps.is_available()
                    ),
                },
            )
        elif clean_path in ("/v1/models", "/models"):
            self.send_json_response(
                200,
                {
                    "object": "list",
                    "data": [
                        {
                            "id": current_model_name,
                            "object": "model",
                            "owned_by": "openai-whisper",
                        }
                    ],
                },
            )
        else:
            self.send_json_response(404, {"error": "Endpoint not found"})

    def do_POST(self):
        clean_path = self.path.split("?")[0]
        if clean_path not in ("/v1/audio/transcriptions", "/audio/transcriptions"):
            self.send_json_response(404, {"error": f"Unknown endpoint: {clean_path}"})
            return

        content_type = self.headers.get("Content-Type", "")
        try:
            content_length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            self.send_json_response(400, {"error": "Invalid Content-Length header"})
            return

        if content_length <= 0:
            self.send_json_response(
                400, {"error": "Content-Length must be greater than zero"}
            )
            return

        body = self.rfile.read(content_length)
        audio_file_path = None
        temp_files_to_clean = []
        language = None
        word_timestamps = False

        try:
            if "multipart/form-data" in content_type:
                # Parse multipart form
                hdr = f"Content-Type: {content_type}\r\n\r\n".encode("utf-8")
                msg = BytesParser(policy=email.policy.default).parsebytes(hdr + body)

                for part in msg.iter_parts():
                    name = part.get_param("name", header="content-disposition")
                    filename = part.get_filename()

                    if name == "file":
                        file_data = part.get_payload(decode=True)
                        if file_data:
                            ext = os.path.splitext(filename)[1] if filename else ".m4a"
                            if not ext:
                                ext = ".m4a"
                            tmp = tempfile.NamedTemporaryFile(suffix=ext, delete=False)
                            temp_files_to_clean.append(tmp.name)
                            tmp.write(file_data)
                            tmp.close()
                            audio_file_path = tmp.name
                    elif name in ("path", "file_path"):
                        path_val = part.get_payload(decode=True).decode("utf-8").strip()
                        if path_val and os.path.isfile(path_val):
                            audio_file_path = path_val
                    elif name == "language":
                        lang_val = part.get_payload(decode=True).decode("utf-8").strip()
                        if lang_val:
                            language = lang_val
                    elif name in ("timestamp_granularities[]", "timestamp_granularities"):
                        gran_val = part.get_payload(decode=True).decode("utf-8").strip().lower()
                        if "word" in gran_val:
                            word_timestamps = True
                    elif name == "word_timestamps":
                        wt_val = part.get_payload(decode=True).decode("utf-8").strip().lower()
                        if wt_val in ("true", "1", "yes"):
                            word_timestamps = True

            elif "application/json" in content_type:
                json_data = json.loads(body.decode("utf-8"))
                path_val = (
                    json_data.get("path")
                    or json_data.get("file_path")
                    or json_data.get("file")
                )
                if path_val and os.path.isfile(path_val):
                    audio_file_path = path_val
                language = json_data.get("language")
                raw_wt = json_data.get("word_timestamps")
                if isinstance(raw_wt, bool):
                    word_timestamps = raw_wt
                elif isinstance(raw_wt, str) and raw_wt.strip().lower() in ("true", "1", "yes"):
                    word_timestamps = True
                raw_gran = json_data.get("timestamp_granularities")
                if isinstance(raw_gran, list) and any(
                    str(g).strip().lower() == "word" for g in raw_gran
                ):
                    word_timestamps = True
                elif isinstance(raw_gran, str) and "word" in raw_gran.lower():
                    word_timestamps = True

            else:
                self.send_json_response(
                    400,
                    {
                        "error": "Unsupported Content-Type. Expected multipart/form-data or application/json"
                    },
                )
                return

            if not audio_file_path or not os.path.isfile(audio_file_path):
                self.send_json_response(
                    400,
                    {
                        "error": "No valid audio file provided in request (via 'file' upload or local 'path')"
                    },
                )
                return

            def _run_transcribe(target_model):
                start_time = time.time()
                transcribe_kwargs = {
                    "audio": audio_file_path,
                    "condition_on_previous_text": False,
                    "verbose": False,
                }
                if language:
                    transcribe_kwargs["language"] = language
                if word_timestamps:
                    transcribe_kwargs["word_timestamps"] = True

                # Explicitly disable FP16 when running on CPU to avoid UserWarning
                # from Whisper ("FP16 is not supported on CPU; using FP32 instead")
                is_cpu = False
                if hasattr(target_model, "device"):
                    if isinstance(target_model.device, torch.device):
                        is_cpu = target_model.device.type == "cpu"
                    elif isinstance(target_model.device, str):
                        is_cpu = target_model.device == "cpu"
                if not is_cpu and current_device == "cpu":
                    is_cpu = True

                if is_cpu:
                    transcribe_kwargs["fp16"] = False

                res = target_model.transcribe(**transcribe_kwargs)
                elapsed = time.time() - start_time
                self.log_message("Transcription completed in %.2fs", elapsed)
                return res

            if model_pool is not None:
                worker_model, worker_lock = model_pool.get()
                try:
                    with worker_lock:
                        result = _run_transcribe(worker_model)
                finally:
                    model_pool.put((worker_model, worker_lock))
            else:
                # Transcribe with model lock to ensure single-threaded execution per instance
                with model_lock:
                    result = _run_transcribe(model)

            segments = []
            all_words = []
            for i, seg in enumerate(result.get("segments", [])):
                seg_entry = {
                    "id": seg.get("id", i),
                    "start": float(seg.get("start", 0.0)),
                    "end": float(seg.get("end", 0.0)),
                    "text": str(seg.get("text", "")).strip(),
                    "avg_logprob": float(seg.get("avg_logprob", 0.0)),
                }
                raw_words = seg.get("words")
                if isinstance(raw_words, list):
                    parsed_words = []
                    for w in raw_words:
                        if not isinstance(w, dict):
                            continue
                        w_text = str(w.get("word", "")).strip()
                        if not w_text:
                            continue
                        w_entry = {
                            "word": w_text,
                            "start": float(w.get("start", 0.0)),
                            "end": float(w.get("end", 0.0)),
                        }
                        if w.get("probability") is not None:
                            w_entry["probability"] = float(w["probability"])
                        parsed_words.append(w_entry)
                        all_words.append(w_entry)
                    seg_entry["words"] = parsed_words
                segments.append(seg_entry)

            resp_payload = {
                "text": str(result.get("text", "")).strip(),
                "language": str(result.get("language", "")),
                "duration": segments[-1]["end"] if segments else 0.0,
                "segments": segments,
            }
            if word_timestamps or all_words:
                resp_payload["words"] = all_words

            self.send_json_response(200, resp_payload)

        except Exception as e:
            err_msg = str(e)
            sys.stderr.write(f"Transcription error: {err_msg}\n")
            status_code = (
                400
                if (
                    "Failed to load audio" in err_msg
                    or "does not contain any stream" in err_msg
                )
                else 500
            )
            self.send_json_response(status_code, {"error": err_msg})

        finally:
            for tmp_path in temp_files_to_clean:
                if tmp_path and os.path.exists(tmp_path):
                    try:
                        os.remove(tmp_path)
                    except OSError:
                        pass


class MultiHostThreadingHTTPServer(ThreadingHTTPServer):
    """
    Threading HTTP server capable of binding and listening to multiple
    host interfaces simultaneously (e.g. dual-stack '0.0.0.0,::').
    """

    def __init__(self, hosts: list[str] | str, port: int, RequestHandlerClass):
        if isinstance(hosts, str):
            hosts = parse_hosts(hosts)
        self.hosts = hosts
        self.port = port
        self.sockets = []
        self._shutdown_event = threading.Event()
        self._is_shut_down = threading.Event()

        # Initialize BaseServer without binding self.socket
        super().__init__((hosts[0], port), RequestHandlerClass, bind_and_activate=False)
        self.socket.close()

        try:
            for host in hosts:
                clean_host = host.strip("[]")
                family = socket.AF_INET6 if ":" in clean_host else socket.AF_INET
                s = socket.socket(family, socket.SOCK_STREAM)
                s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                if (
                    family == socket.AF_INET6
                    and hasattr(socket, "IPPROTO_IPV6")
                    and hasattr(socket, "IPV6_V6ONLY")
                ):
                    try:
                        s.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1)
                    except OSError:
                        pass
                s.bind((clean_host, port))
                s.listen(self.request_queue_size)
                self.sockets.append(s)
            self.socket = self.sockets[0]
            self.server_address = self.socket.getsockname()
        except Exception:
            self.server_close()
            raise

    def serve_forever(self, poll_interval: float = 0.5):
        self._is_shut_down.clear()
        try:
            with selectors.DefaultSelector() as selector:
                for sock in self.sockets:
                    selector.register(sock, selectors.EVENT_READ, data=sock)
                while not self._shutdown_event.is_set():
                    ready = selector.select(poll_interval)
                    if self._shutdown_event.is_set():
                        break
                    for key, mask in ready:
                        sock = key.data
                        try:
                            request, client_address = sock.accept()
                        except OSError:
                            continue
                        if self.verify_request(request, client_address):
                            try:
                                self.process_request(request, client_address)
                            except Exception:
                                self.handle_error(request, client_address)
                                self.shutdown_request(request)
                            except:
                                self.shutdown_request(request)
                                raise
                        else:
                            self.shutdown_request(request)
                    self.service_actions()
        finally:
            self._is_shut_down.set()

    def shutdown(self):
        self._shutdown_event.set()
        self._is_shut_down.wait()

    def server_close(self):
        for sock in self.sockets:
            try:
                sock.close()
            except OSError:
                pass


def main():
    global model, model_pool, current_model_name, current_device, current_workers
    args = parse_args()

    current_model_name = args.model
    current_device = resolve_device(args.device)
    current_workers = max(1, int(args.workers))

    print(
        f"Loading {current_workers} Whisper model worker(s) '{current_model_name}' on device '{current_device}'..."
    )
    load_start = time.time()
    if current_workers == 1:
        model = whisper.load_model(current_model_name, device=current_device)
        model_pool = None
    else:
        cuda_count = torch.cuda.device_count() if current_device == "cuda" else 0
        pool = queue.Queue()
        for idx in range(current_workers):
            worker_device = resolve_worker_device(
                current_device, idx, current_workers, cuda_count
            )
            inst = whisper.load_model(current_model_name, device=worker_device)
            if idx == 0:
                model = inst
            pool.put((inst, threading.Lock()))
        model_pool = pool
    load_time = time.time() - load_start
    print(f"Model '{current_model_name}' ({current_workers} worker(s)) successfully loaded in {load_time:.2f}s.")

    hosts = parse_hosts(args.host)
    server = MultiHostThreadingHTTPServer(hosts, args.port, WhisperRequestHandler)
    for host in hosts:
        host_display = f"[{host}]" if ":" in host else host
        print(f"Whisper server listening on http://{host_display}:{args.port}")
        print(
            f"Whisper transcription endpoint: http://{host_display}:{args.port}/v1/audio/transcriptions"
        )

    def handle_shutdown(signum, frame):
        print(f"\nReceived signal {signum}, shutting down Whisper server...")
        threading.Thread(target=server.shutdown).start()

    signal.signal(signal.SIGINT, handle_shutdown)
    signal.signal(signal.SIGTERM, handle_shutdown)

    try:
        server.serve_forever()
    finally:
        server.server_close()
        print("Whisper server stopped.")


if __name__ == "__main__":
    main()
