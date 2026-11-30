# Security

## Current state

| Area | Current behavior | Risk | Target |
|---|---|---|---|
| GUI ↔ runtime (editing) | Neovim RPC on `127.0.0.1:7777` | Not LAN-exposed, but unauthenticated and reachable by local apps | Authenticated proxy for editor traffic |
| GUI ↔ supervisor (control) | Abstract AF_UNIX with `SO_PEERCRED` where permitted; loopback-only TCP fallback on Android SELinux denial; rotating token | Shared token file is readable in Download; TCP cannot prove peer UID | Keep token memory-only when Android exposes a secure handshake |
| Termux wake | `com.termux.RUN_COMMAND` with signature permission, `allow-external-apps=true` | Any app holding the permission can request command execution; command is fixed by the APK | Keep command fixed; add explicit per-session token in command environment |
| Credentials | OpenCode config exists under `~/.config/opencode/service.json`; nothing is bundled | Config file permissions and provider keys must be audited | Android Keystore or mode-0600 files, never in APK |
| AI tool execution | OpenCode TUI, user-driven | Agent may request file writes/commands | Permission broker with explicit GUI approval and allow-list |
| Filesystem | App assets + Termux home + shared Download logs | Logs may contain paths/previews | Restrict logs, redact credentials, define project boundaries |
| Package integrity | APK signed v2/v3 with local debug key | Debug key is not a release identity | Release keystore + published SHA256 manifest |
| Runtime isolation | GUI UID and Termux UID are allow-listed; supervisor owns control IPC | Editing still bypasses the supervisor | Supervisor mediates editor traffic too |

## Non-negotiable rules

1. Never hardcode API keys, tokens or provider credentials.
2. Never expose an unauthenticated development server beyond loopback.
3. Never execute destructive commands without explicit user approval.
4. Never permit an AI agent to bypass the permission broker.
5. Never bundle user projects or caches into the APK.

## Implemented IPC control plane

- Transport: supervisor-owned abstract AF_UNIX socket. On Android, where
  SELinux denies the app UID access to that socket, the supervisor also binds
  a loopback-only TCP fallback; it never binds a LAN address.
- Authentication:
  - AF_UNIX connections check `SO_PEERCRED` before reading any frame.
  - TCP connections rely on the one-time token and loopback-only bind; peer UID
    cannot be proven.
  - Random one-time token published in a mode-0600 JSON handshake file.
  - First frame must be `HELLO`; the server rotates the token after success.
- Framing: 4-byte little-endian length prefix + JSON; 1 MiB hard limit.
- Implemented methods: `health`, `capabilities`, `nvim.status`,
  `opencode.project`, `opencode.session.create`, `opencode.prompt`,
  `opencode.diff`, `opencode.permission.requests`,
  `opencode.permission.reply`, `opencode.config`, `opencode.providers`.
- Logs contain method names and error codes only, never tokens, payloads or
  provider credentials.

## Remaining IPC work

Editor traffic still uses the raw loopback Neovim RPC. Full supervisor
mediation, reconnect/resume, `terminal.*`, `process.*`, `fs.*`, and the explicit
AI approval UI remain unimplemented. No AI tool action may be approved
automatically.

## Permission model for AI actions

- `read`: allowed inside project root.
- `write`: requires approval unless the user enabled a narrow auto-approve scope.
- `shell`: requires per-command approval.
- `network`: explicit opt-in per session.
- `destructive` (delete, reset, force push): always denied without explicit tap.

## Logging

- Logs must never contain credentials, raw auth headers or provider keys.
- File-content previews are truncated and redacted.
- Debug logs are written to shared Download for field diagnosis; production
  builds should default to app-private logs.

## Release checklist

- [ ] Replace debug key with release key.
- [ ] Set `android:debuggable=false`.
- [ ] Publish SHA256 of every release APK.
- [ ] Verify no credentials in assets/config (`tools/verify-apk.sh` checks the APK).
- [ ] Verify no user projects bundled (`tools/verify-apk.sh` fails on `hello.cpp`, `.git`, keystores).
- [x] Verify AF_UNIX peer UID checks, loopback-only TCP fallback, and oversized-frame rejection.
- [ ] Replace the shared Download token file with a secure Android handshake.
