#!/usr/bin/env python3
"""Collect a redacted toolchain and device report for DemilVim.

This script never reads OpenCode credentials or IPC tokens. It records tool
versions, selected Android properties, runtime status, and the installed APK
hash so performance results can be tied to an exact environment.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

DEFAULT_STATUS = Path("/sdcard/Download/neovide-runtime.json")
DEFAULT_TOKEN = Path("/sdcard/Download/demilvim-ipc.json")
DEFAULT_APK = Path("/sdcard/Download/DemilVim-final.apk")

VERSION_COMMANDS: dict[str, tuple[str, ...]] = {
    "rustc": ("rustc", "--version"),
    "cargo": ("cargo", "--version"),
    "clang": ("clang", "--version"),
    "clangxx": ("clang++", "--version"),
    "cmake": ("cmake", "--version"),
    "ninja": ("ninja", "--version"),
    "python": ("python3", "--version"),
    "node": ("node", "--version"),
    "bun": ("bun", "--version"),
    "git": ("git", "--version"),
    "nvim": ("nvim", "--version"),
    "opencode": ("opencode", "--version"),
}

PROPERTIES = (
    "ro.product.model",
    "ro.product.device",
    "ro.build.version.release",
    "ro.build.version.sdk",
    "ro.hardware",
    "ro.board.platform",
)

REDACT = re.compile(r"(?i)(password|token|secret|api[_-]?key)\s*[:=]\s*\S+")


def sanitize(text: str, limit: int = 240) -> str:
    cleaned = REDACT.sub("[redacted]", text).strip()
    cleaned = " ".join(cleaned.split())
    if len(cleaned) > limit:
        cleaned = cleaned[: limit - 3] + "..."
    return cleaned


def run(args: tuple[str, ...] | list[str], timeout: float = 10.0) -> tuple[bool, str]:
    try:
        result = subprocess.run(
            list(args),
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        return False, sanitize(str(error))
    output = result.stdout or result.stderr
    return result.returncode == 0, sanitize(output)


def android_binary(name: str) -> str | None:
    path = f"/system/bin/{name}"
    return path if os.path.exists(path) else None


def android_properties() -> dict[str, str]:
    getprop = android_binary("getprop")
    if not getprop:
        return {}
    values: dict[str, str] = {}
    for key in PROPERTIES:
        ok, output = run([getprop, key], timeout=5)
        if ok and output:
            values[key] = output
    return values


def display_info() -> dict[str, str]:
    wm = android_binary("wm")
    if not wm:
        return {}
    result: dict[str, str] = {}
    for key, args in (("size", [wm, "size"]), ("density", [wm, "density"])):
        ok, output = run(args, timeout=5)
        if ok and output:
            result[key] = output
    return result


def tool_versions() -> dict[str, dict[str, Any]]:
    report: dict[str, dict[str, Any]] = {}
    for name, command in VERSION_COMMANDS.items():
        found = shutil.which(command[0])
        if not found:
            report[name] = {"present": False}
            continue
        ok, output = run(command)
        report[name] = {"present": True, "ok": ok, "version": output}
    return report


def file_hash(path: Path) -> str | None:
    if not path.is_file():
        return None
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_json(path: Path) -> dict[str, Any] | None:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError, UnicodeDecodeError):
        return None
    return value if isinstance(value, dict) else None


def runtime_report(status_path: Path, token_path: Path, apk_path: Path) -> dict[str, Any]:
    status = read_json(status_path)
    token_data = read_json(token_path)
    ipc: dict[str, Any] = {"token_present": False}
    if token_data:
        ipc = {
            "token_present": isinstance(token_data.get("token"), str)
            and bool(token_data["token"]),
            "socket": token_data.get("socket"),
            "pid": token_data.get("pid"),
            "uid": token_data.get("uid"),
            "protocol": token_data.get("v"),
        }
    return {
        "status_file": str(status_path),
        "status": status,
        "ipc": ipc,
        "apk": {"path": str(apk_path), "sha256": file_hash(apk_path)},
    }


def build_report(status_path: Path, token_path: Path, apk_path: Path) -> dict[str, Any]:
    return {
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "host": {
            "platform": os.uname().sysname,
            "machine": os.uname().machine,
            "uid": os.getuid(),
        },
        "android": {
            "properties": android_properties(),
            "display": display_info(),
        },
        "tools": tool_versions(),
        "runtime": runtime_report(status_path, token_path, apk_path),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", help="write JSON report to this path")
    parser.add_argument("--status", type=Path, default=DEFAULT_STATUS)
    parser.add_argument("--token", type=Path, default=DEFAULT_TOKEN)
    parser.add_argument("--apk", type=Path, default=DEFAULT_APK)
    args = parser.parse_args()

    report = build_report(args.status, args.token, args.apk)
    encoded = json.dumps(report, indent=2, sort_keys=True) + "\n"
    if args.out:
        Path(args.out).write_text(encoded, encoding="utf-8")
        print(f"wrote {args.out}")
    else:
        print(encoded, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
