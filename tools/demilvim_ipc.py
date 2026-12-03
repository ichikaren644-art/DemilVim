#!/usr/bin/env python3
"""Supervisor-owned authenticated local IPC endpoint for DemilVim.

Transport: abstract AF_UNIX socket with SO_PEERCRED UID check, plus a
loopback-only TCP fallback for Android clients blocked by SELinux. Both carry
the same one-time token and 4-byte little-endian length-prefixed JSON frames.
Only method names and error codes are logged; payloads and tokens never are.
"""

import json
import os
import secrets
import selectors
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

from opencode_bridge import BridgeError, OpenCodeBridge

PROTOCOL_VERSION = 1
DEFAULT_MAX_FRAME = 1024 * 1024
HELLO_TIMEOUT = 5.0
REQUEST_TIMEOUT = 10.0
SO_PEERCRED = getattr(socket, "SO_PEERCRED", 17)

SOCKET_NAME = os.environ.get("DEMILVIM_SOCKET_NAME", "demilvim.ipc").encode()
TCP_HOST = "127.0.0.1"
TCP_PORT = int(os.environ.get("DEMILVIM_TCP_PORT", "0"))
TOKEN_FILE = Path(
    os.environ.get("DEMILVIM_TOKEN_FILE", "/sdcard/Download/demilvim-ipc.json")
)
NVIM_SERVER = os.environ.get("DEMILVIM_NVIM_SERVER", "127.0.0.1:7777")
MAX_FRAME = int(os.environ.get("DEMILVIM_MAX_FRAME", str(DEFAULT_MAX_FRAME)))

ALLOWED_UIDS = {
    int(part)
    for part in os.environ.get("DEMILVIM_ALLOWED_UIDS", "").split(",")
    if part.strip().isdigit()
}
if not ALLOWED_UIDS:
    ALLOWED_UIDS.add(os.getuid())

METHODS = (
    "HELLO",
    "health",
    "capabilities",
    "nvim.status",
    "opencode.project",
    "opencode.session.create",
    "opencode.prompt",
    "opencode.diff",
    "opencode.permission.requests",
    "opencode.permission.reply",
    "opencode.config",
    "opencode.providers",
)

_state_lock = threading.Lock()
_current_token = secrets.token_urlsafe(32)
_stopping = False
_started_at = time.monotonic()
_tcp_port = 0
opencode = OpenCodeBridge()


class IpcError(Exception):
    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


class ClientClosed(Exception):
    """The peer closed a framed connection normally."""


def log(message: str) -> None:
    print(f"[demilvim-ipc] {message}", flush=True)


def publish_token(token: str) -> None:
    """Atomically publish the token file shared with the Android GUI."""
    TOKEN_FILE.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "v": PROTOCOL_VERSION,
        "socket": SOCKET_NAME.decode(errors="replace"),
        "tcp_host": TCP_HOST,
        "tcp_port": _tcp_port,
        "token": token,
        "pid": os.getpid(),
        "uid": os.getuid(),
        "ts": int(time.time()),
    }
    tmp = TOKEN_FILE.with_name(TOKEN_FILE.name + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, separators=(",", ":"))
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(tmp, TOKEN_FILE)


def recv_exact(sock: socket.socket, count: int) -> bytes:
    data = bytearray()
    while len(data) < count:
        chunk = sock.recv(count - len(data))
        if not chunk:
            raise ClientClosed()
        data.extend(chunk)
    return bytes(data)


def recv_frame(sock: socket.socket) -> dict:
    header = recv_exact(sock, 4)
    length = struct.unpack("<I", header)[0]
    if length == 0:
        raise IpcError("BAD_REQUEST", "empty frame")
    if length > MAX_FRAME:
        raise IpcError("FRAME_TOO_LARGE", "frame exceeds maximum size")
    raw = recv_exact(sock, length)
    try:
        value = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise IpcError("BAD_REQUEST", "invalid JSON payload") from error
    if not isinstance(value, dict):
        raise IpcError("BAD_REQUEST", "payload must be an object")
    return value


def send_frame(sock: socket.socket, value: dict) -> None:
    raw = json.dumps(value, separators=(",", ":"), sort_keys=True).encode("utf-8")
    if len(raw) > MAX_FRAME:
        raise IpcError("FRAME_TOO_LARGE", "response exceeds maximum size")
    sock.sendall(struct.pack("<I", len(raw)) + raw)


def send_error(sock: socket.socket, request_id, code: str, message: str) -> None:
    try:
        send_frame(
            sock,
            {
                "v": PROTOCOL_VERSION,
                "id": request_id,
                "ok": False,
                "error": {"code": code, "message": message},
            },
        )
    except OSError:
        pass


def peer_uid(sock: socket.socket) -> int:
    try:
        credentials = sock.getsockopt(
            socket.SOL_SOCKET, SO_PEERCRED, struct.calcsize("3i")
        )
    except OSError as error:
        raise IpcError("PEER_DENIED", "peer credentials unavailable") from error
    _pid, uid, _gid = struct.unpack("3i", credentials)
    return uid


def nvim_status() -> dict:
    # This Neovim build's `--remote-expr` client can hang forever waiting for a
    # reply even when the server is healthy. Ask the running nvim main loop to
    # write a status file with `--remote-send` (which returns immediately), then
    # read it back. A truly hung server simply never writes the file.
    descriptor, marker = tempfile.mkstemp(prefix="demilvim-status-", suffix=".json")
    os.close(descriptor)
    os.unlink(marker)
    lua = (
        "vim.fn.writefile({vim.fn.json_encode({pid=vim.fn.getpid(),"
        "mode=vim.api.nvim_get_mode().mode,uis=#vim.api.nvim_list_uis(),"
        "changed=#vim.tbl_filter(function(b) return b.changed == 1 end, "
        f"vim.fn.getbufinfo())}})}}, '{marker}')"
    )
    try:
        try:
            subprocess.run(
                [
                    "nvim",
                    "--clean",
                    "-u",
                    "NONE",
                    "--server",
                    NVIM_SERVER,
                    "--remote-send",
                    f"<Cmd>lua {lua}<CR>",
                ],
                capture_output=True,
                text=True,
                timeout=3,
                check=False,
            )
        except (OSError, subprocess.TimeoutExpired) as error:
            raise IpcError("NVIM_UNAVAILABLE", "nvim status probe failed") from error

        deadline = time.monotonic() + 2.5
        while time.monotonic() < deadline:
            try:
                with open(marker, encoding="utf-8") as handle:
                    raw = handle.read()
            except FileNotFoundError:
                raw = ""
            if raw:
                try:
                    value = json.loads(raw)
                except json.JSONDecodeError:
                    value = None
                if isinstance(value, dict):
                    return value
            time.sleep(0.05)
        raise IpcError("NVIM_UNAVAILABLE", "nvim status probe timed out")
    finally:
        try:
            os.unlink(marker)
        except OSError:
            pass


def bridge_call(operation: str, params: dict) -> dict:
    try:
        return opencode.call(operation, params)
    except BridgeError as error:
        raise IpcError(error.code, error.message) from error


def dispatch(method: str, params: dict) -> dict:
    if method == "health":
        return {
            "state": "ok",
            "server": "demilvim-ipc",
            "version": PROTOCOL_VERSION,
            "pid": os.getpid(),
            "uid": os.getuid(),
            "uptime_ms": int((time.monotonic() - _started_at) * 1000),
        }
    if method == "capabilities":
        return {
            "version": PROTOCOL_VERSION,
            "transport": "abstract-unix+loopback-tcp-fallback",
            "methods": list(METHODS),
            "max_frame_bytes": MAX_FRAME,
            "auth": "peer-uid-on-unix+one-time-token",
        }
    if method == "nvim.status":
        return nvim_status()
    if method == "opencode.project":
        return bridge_call("project.list", params)
    if method == "opencode.session.create":
        return bridge_call("session.create", params)
    if method == "opencode.prompt":
        return bridge_call("session.prompt", params)
    if method == "opencode.diff":
        return bridge_call("session.diff", params)
    if method == "opencode.permission.requests":
        return bridge_call("session.permission.list", params)
    if method == "opencode.permission.reply":
        return bridge_call("session.permission.reply", params)
    if method == "opencode.config":
        return bridge_call("config.get", params)
    if method == "opencode.providers":
        return bridge_call("provider.list", params)
    if method == "shutdown":
        raise IpcError("NOT_IMPLEMENTED", "shutdown is owned by the supervisor")
    raise IpcError("UNKNOWN_METHOD", "method is not registered")


def handle_connection(conn: socket.socket, transport: str) -> None:
    request_id = None
    method = "-"
    conn.settimeout(REQUEST_TIMEOUT)
    try:
        if transport == "unix":
            uid = peer_uid(conn)
            if uid not in ALLOWED_UIDS:
                log(f"transport={transport} denied uid={uid} code=PEER_DENIED")
                send_error(conn, None, "PEER_DENIED", "peer UID is not allowed")
                return
        else:
            # TCP has no peer credentials; the one-time token is the boundary.
            uid = -1

        hello = recv_frame(conn)
        request_id = hello.get("id")
        method = str(hello.get("method", "-"))
        params = hello.get("params")
        supplied = params.get("token") if isinstance(params, dict) else None

        global _current_token
        with _state_lock:
            token_ok = isinstance(supplied, str) and secrets.compare_digest(
                supplied, _current_token
            )
            if token_ok:
                _current_token = secrets.token_urlsafe(32)
                publish_token(_current_token)

        if not token_ok:
            log(f"transport={transport} denied uid={uid} method={method} code=DENIED")
            send_error(conn, request_id, "DENIED", "HELLO token rejected")
            return

        log(f"transport={transport} accepted uid={uid} method={method} code=OK")
        send_frame(
            conn,
            {
                "v": PROTOCOL_VERSION,
                "id": request_id,
                "ok": True,
                "result": {"authenticated": True, "version": PROTOCOL_VERSION},
            },
        )

        while True:
            try:
                method = "-"
                request = recv_frame(conn)
                request_id = request.get("id")
                method = str(request.get("method", "-"))
                if request.get("v") != PROTOCOL_VERSION:
                    raise IpcError("BAD_REQUEST", "unsupported protocol version")
                params = request.get("params", {})
                if not isinstance(params, dict):
                    raise IpcError("BAD_REQUEST", "params must be an object")
                result = dispatch(method, params)
                log(f"transport={transport} ok uid={uid} method={method} code=OK")
                send_frame(
                    conn,
                    {
                        "v": PROTOCOL_VERSION,
                        "id": request_id,
                        "ok": True,
                        "result": result,
                    },
                )
            except ClientClosed:
                return
            except IpcError as error:
                log(
                    f"transport={transport} error uid={uid} method={method} code={error.code}"
                )
                send_error(conn, request_id, error.code, error.message)
                # Framing errors leave the stream misaligned; close those.
                if error.code in ("BAD_REQUEST", "FRAME_TOO_LARGE"):
                    return
    except ClientClosed:
        log(f"transport={transport} closed")
    except IpcError as error:
        log(
            f"transport={transport} error uid={uid if 'uid' in locals() else '-'} "
            f"method={method} code={error.code}"
        )
        send_error(conn, request_id, error.code, error.message)
    except socket.timeout:
        # The Android client uses short-lived authenticated connections; an
        # idle timeout is an ordinary close, not a failed request.
        log(f"transport={transport} closed idle")
    except (OSError, ValueError) as error:
        log(
            f"transport={transport} error uid={uid if 'uid' in locals() else '-'} "
            f"method={method} code=INTERNAL"
        )
        send_error(conn, request_id, "INTERNAL", "request failed")
    finally:
        try:
            conn.close()
        except OSError:
            pass


def on_signal(_signum, _frame) -> None:
    global _stopping
    _stopping = True


def main() -> int:
    global _tcp_port
    signal.signal(signal.SIGTERM, on_signal)
    signal.signal(signal.SIGINT, on_signal)

    unix_listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    tcp_listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        unix_listener.bind(b"\0" + SOCKET_NAME)
        unix_listener.listen(16)
        tcp_listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        tcp_listener.bind((TCP_HOST, TCP_PORT))
        tcp_listener.listen(16)
        _tcp_port = int(tcp_listener.getsockname()[1])
    except OSError as error:
        log(f"failed to bind IPC listeners: {error}")
        unix_listener.close()
        tcp_listener.close()
        return 1

    publish_token(_current_token)
    log(
        f"ready socket=@{SOCKET_NAME.decode(errors='replace')} "
        f"tcp={TCP_HOST}:{_tcp_port} allowed_uids={len(ALLOWED_UIDS)} "
        f"max_frame={MAX_FRAME}"
    )

    selector = selectors.DefaultSelector()
    selector.register(unix_listener, selectors.EVENT_READ, data="unix")
    selector.register(tcp_listener, selectors.EVENT_READ, data="tcp")
    try:
        while not _stopping:
            for key, _mask in selector.select(timeout=1.0):
                try:
                    conn, _address = key.fileobj.accept()
                except OSError:
                    continue
                threading.Thread(
                    target=handle_connection, args=(conn, key.data), daemon=True
                ).start()
    finally:
        opencode.stop()
        selector.close()
        unix_listener.close()
        tcp_listener.close()
        try:
            TOKEN_FILE.unlink()
        except FileNotFoundError:
            pass
        log("stopped")
    return 0


if __name__ == "__main__":
    sys.exit(main())
