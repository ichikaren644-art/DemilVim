#!/usr/bin/env python3
"""End-to-end test for the DemilVim supervisor IPC endpoint."""

import json
import os
import secrets
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Callable

PROJECT = Path(__file__).resolve().parent.parent
SERVER = PROJECT / "tools" / "demilvim_ipc.py"
TOKEN_FILE = Path(
    os.environ.get("DEMILVIM_TOKEN_FILE", "/sdcard/Download/demilvim-ipc.json")
)
SOCKET_NAME = os.environ.get("DEMILVIM_SOCKET_NAME", "demilvim.ipc").encode()
MAX_FRAME = int(os.environ.get("DEMILVIM_MAX_FRAME", str(1024 * 1024)))


def read_token() -> dict:
    return json.loads(TOKEN_FILE.read_text(encoding="utf-8"))


def recv_exact(sock: socket.socket, count: int) -> bytes:
    data = bytearray()
    while len(data) < count:
        chunk = sock.recv(count - len(data))
        if not chunk:
            raise AssertionError("connection closed before frame completed")
        data.extend(chunk)
    return bytes(data)


def recv_frame(sock: socket.socket) -> dict:
    length = struct.unpack("<I", recv_exact(sock, 4))[0]
    assert 0 < length <= MAX_FRAME, f"bad frame length {length}"
    value = json.loads(recv_exact(sock, length).decode("utf-8"))
    assert isinstance(value, dict)
    return value


def send_frame(sock: socket.socket, value: dict) -> None:
    raw = json.dumps(value, separators=(",", ":"), sort_keys=True).encode("utf-8")
    sock.sendall(struct.pack("<I", len(raw)) + raw)


def connect(name: bytes = SOCKET_NAME) -> socket.socket:
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(6)
    sock.connect(b"\0" + name)
    return sock


def connect_tcp() -> socket.socket:
    data = read_token()
    host = data.get("tcp_host", "127.0.0.1")
    port = data.get("tcp_port")
    assert host == "127.0.0.1", f"IPC TCP host is not loopback: {host!r}"
    assert isinstance(port, int) and 0 < port < 65536, f"bad IPC TCP port: {port!r}"
    sock = socket.create_connection((host, port), timeout=6)
    sock.settimeout(6)
    return sock


def request(sock: socket.socket, request_id: int, method: str, params=None) -> dict:
    send_frame(
        sock,
        {
            "v": 1,
            "id": request_id,
            "method": method,
            "params": params if params is not None else {},
        },
    )
    return recv_frame(sock)


def expect_error(response: dict, code: str) -> None:
    assert response.get("ok") is False, response
    assert response.get("error", {}).get("code") == code, response


def check_transport(
    label: str, connector: Callable[[], socket.socket], check_opencode: bool = False
) -> str:
    token = read_token()["token"]

    with connector() as sock:
        bad = request(sock, 1, "HELLO", {"token": secrets.token_urlsafe(16)})
        expect_error(bad, "DENIED")
        print(f"PASS {label}: bad_token_rejected")

    unchanged = read_token()["token"]
    assert unchanged == token, f"{label}: rejected HELLO rotated the token"
    print(f"PASS {label}: rejected_hello_keeps_token")

    with connector() as sock:
        hello = request(sock, 2, "HELLO", {"token": token})
        assert hello.get("ok") is True, hello
        print(f"PASS {label}: hello")
        rotated = read_token()["token"]
        assert rotated != token, f"{label}: token did not rotate after HELLO"
        print(f"PASS {label}: token_rotation")

        health = request(sock, 3, "health")
        assert health.get("ok") is True and health["result"]["state"] == "ok", health
        print(f"PASS {label}: health")

        capabilities = request(sock, 4, "capabilities")
        assert capabilities.get("ok") is True, capabilities
        assert "nvim.status" in capabilities["result"]["methods"], capabilities
        print(f"PASS {label}: capabilities")

        status = request(sock, 5, "nvim.status")
        assert status.get("ok") is True, status
        assert "pid" in status["result"], status
        print(f"PASS {label}: nvim_status")

        if check_opencode and os.environ.get("DEMILVIM_TEST_OPENCODE") == "1":
            project = request(sock, 6, "opencode.project")
            assert project.get("ok") is True, project
            print(f"PASS {label}: opencode_project")
            providers = request(sock, 7, "opencode.providers")
            assert providers.get("ok") is True, providers
            print(f"PASS {label}: opencode_providers")

        unknown = request(sock, 8, "does.not.exist")
        expect_error(unknown, "UNKNOWN_METHOD")
        print(f"PASS {label}: unknown_method")

        sock.sendall(struct.pack("<I", MAX_FRAME + 1))
        oversized = recv_frame(sock)
        expect_error(oversized, "FRAME_TOO_LARGE")
        print(f"PASS {label}: frame_limit")

    return rotated


def peer_denied_check() -> None:
    tmp = Path(tempfile.mkdtemp(dir="/data/data/com.termux/files/usr/tmp/opencode"))
    name = f"demilvim.test.{os.getpid()}".encode()
    token_file = tmp / "token.json"
    env = dict(os.environ)
    env.update(
        {
            "DEMILVIM_SOCKET_NAME": name.decode(),
            "DEMILVIM_TOKEN_FILE": str(token_file),
            "DEMILVIM_ALLOWED_UIDS": "65534",
        }
    )
    process = subprocess.Popen(
        [sys.executable, str(SERVER)],
        env=env,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    try:
        for _ in range(50):
            if token_file.exists():
                break
            time.sleep(0.1)
        else:
            raise AssertionError("test IPC server did not publish a token")
        with connect(name) as sock:
            response = recv_frame(sock)
        expect_error(response, "PEER_DENIED")
        print("PASS peer_uid_check")
    finally:
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
        shutil.rmtree(tmp, ignore_errors=True)


def main() -> int:
    unix_name = read_token()["socket"].encode()
    check_transport(
        "unix", lambda: connect(unix_name), check_opencode=True
    )
    tcp_token = check_transport("tcp", connect_tcp)
    peer_denied_check()

    fresh = read_token()["token"]
    assert fresh == tcp_token, "live token changed after the successful TCP HELLO"
    print("ALL_IPC_TESTS_PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
