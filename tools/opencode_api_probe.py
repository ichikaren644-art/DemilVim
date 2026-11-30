#!/usr/bin/env python3
"""Probe a local OpenCode v2 API and print its operation IDs.

This is a development aid for Phase 7. It starts `opencode serve` on loopback,
captures the generated password from its log, queries the OpenAPI document through
`opencode api`, and shuts the server down. No credentials are printed or stored.
"""

from __future__ import annotations

import json
import os
import socket
import subprocess
import sys
import time
from typing import Any


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def main() -> int:
    port = free_port()
    url = f"http://127.0.0.1:{port}"
    proc = subprocess.Popen(
        ["opencode", "serve", "--hostname", "127.0.0.1", "--port", str(port)],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    password = ""
    try:
        assert proc.stdout is not None
        deadline = time.time() + 15
        while time.time() < deadline:
            line = proc.stdout.readline()
            if not line:
                break
            if line.startswith("server password "):
                password = line.split(" ", 2)[2].strip()
                break
        if not password:
            print("opencode serve did not report a password", file=sys.stderr)
            return 1

        env = dict(os.environ, OPENCODE_PASSWORD=password)
        result = subprocess.run(
            ["opencode", "api", "--server", url, "GET", "/openapi.json"],
            capture_output=True,
            text=True,
            env=env,
            timeout=20,
        )
        if result.returncode != 0:
            print(result.stderr.strip(), file=sys.stderr)
            return result.returncode

        doc: dict[str, Any] = json.loads(result.stdout)
        paths = doc.get("paths", {})
        operations: list[str] = []
        for methods in paths.values():
            for spec in methods.values():
                if isinstance(spec, dict) and spec.get("operationId"):
                    operations.append(str(spec["operationId"]))
        print(json.dumps({"server": url, "operations": sorted(operations)}, indent=2))
        return 0
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()


if __name__ == "__main__":
    raise SystemExit(main())
