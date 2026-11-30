#!/usr/bin/env python3
"""In-memory OpenCode serve bridge used by the supervisor IPC endpoint.

The generated `opencode serve` password stays in this process. It is injected
only into child `opencode api` environments and is redacted from error text.
"""

import json
import os
import re
import socket
import subprocess
import threading
import time

SAFE_ID = re.compile(r"^[A-Za-z0-9_.-]{1,128}$")


class BridgeError(Exception):
    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


class OpenCodeBridge:
    def __init__(self, startup_timeout: float = 20.0, request_timeout: float = 30.0):
        self._lock = threading.Lock()
        self._startup_timeout = startup_timeout
        self._request_timeout = request_timeout
        self._process = None
        self._url = ""
        self._password = ""

    def _alive(self) -> bool:
        return self._process is not None and self._process.poll() is None

    def _ensure_server(self) -> None:
        if self._alive():
            return
        port = free_port()
        self._url = f"http://127.0.0.1:{port}"
        process = subprocess.Popen(
            ["opencode", "serve", "--hostname", "127.0.0.1", "--port", str(port)],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        password = ""
        try:
            deadline = time.monotonic() + self._startup_timeout
            while time.monotonic() < deadline and process.stdout is not None:
                line = process.stdout.readline()
                if not line:
                    break
                if line.startswith("server password "):
                    password = line.split(" ", 2)[2].strip()
                    break
        except OSError as error:
            process.terminate()
            raise BridgeError("OPENCODE_UNAVAILABLE", "failed to start opencode") from error
        if not password:
            process.terminate()
            raise BridgeError("OPENCODE_UNAVAILABLE", "opencode serve did not report a password")
        self._process = process
        self._password = password

    def _redact(self, text: str) -> str:
        if self._password:
            text = text.replace(self._password, "[redacted]")
        return text.strip()

    def call(self, operation: str, params: dict) -> dict:
        if not SAFE_ID.fullmatch(operation):
            raise BridgeError("BAD_REQUEST", "invalid operation id")
        if not isinstance(params, dict):
            raise BridgeError("BAD_REQUEST", "params must be an object")

        path_params = params.get("param", {})
        body = params.get("body")
        if path_params is None:
            path_params = {}
        if not isinstance(path_params, dict) or (body is not None and not isinstance(body, dict)):
            raise BridgeError("BAD_REQUEST", "invalid param or body object")

        with self._lock:
            self._ensure_server()
            command = ["opencode", "api", "--server", self._url, operation]
            for key, value in path_params.items():
                if not isinstance(key, str) or not SAFE_ID.fullmatch(key):
                    raise BridgeError("BAD_REQUEST", "invalid parameter name")
                if not isinstance(value, (str, int)) or isinstance(value, bool):
                    raise BridgeError("BAD_REQUEST", "invalid parameter value")
                value_text = str(value)
                if not value_text or "\n" in value_text or "\r" in value_text:
                    raise BridgeError("BAD_REQUEST", "invalid parameter value")
                command.extend(["--param", f"{key}={value_text}"])
            if body is not None:
                command.extend(["--data", json.dumps(body, separators=(",", ":"))])

            environment = dict(os.environ, OPENCODE_PASSWORD=self._password)
            try:
                result = subprocess.run(
                    command,
                    capture_output=True,
                    text=True,
                    env=environment,
                    timeout=self._request_timeout,
                    check=False,
                )
            except (OSError, subprocess.TimeoutExpired) as error:
                raise BridgeError("OPENCODE_ERROR", "opencode api request failed") from error
            if result.returncode != 0:
                raise BridgeError(
                    "OPENCODE_ERROR", self._redact(result.stderr or result.stdout) or "request failed"
                )

        output = result.stdout.strip()
        if not output:
            return {}
        try:
            value = json.loads(output)
        except json.JSONDecodeError:
            return {"raw": output}
        if not isinstance(value, dict):
            return {"value": value}
        return value

    def stop(self) -> None:
        with self._lock:
            if self._process is not None and self._process.poll() is None:
                self._process.terminate()
                try:
                    self._process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    self._process.kill()
            self._process = None
            self._password = ""
            self._url = ""
