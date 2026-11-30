# IPC design

## Current transport

The GUI still attaches directly to Neovim's headless RPC on `127.0.0.1:7777`
for editor grids and input. That loopback channel remains the editing transport.

A separate supervisor-owned authenticated control channel is now implemented
for health, capability discovery, and Neovim status. It does not replace the
editing transport; it is the hardened control plane the OpenCode bridge will
use for approval-gated operations.

## Implemented transport

A supervisor-owned local IPC endpoint with two listeners:

- Preferred: abstract AF_UNIX socket with `SO_PEERCRED` UID allowlist.
- Android fallback: loopback-only TCP on `127.0.0.1:<ephemeral port>`, because
  SELinux blocks the app UID from connecting to the abstract socket (`EACCES`).

Both transports share the same protocol and one-time token:

- First frame must be `HELLO`; the token rotates after a successful HELLO.
- 4-byte little-endian length prefix + JSON payload.
- Strict maximum frame size (1 MiB; 16 MiB only for approved file reads).
- Request IDs and typed error responses.

TCP peer identity cannot be proven. Its boundary is the loopback-only bind plus
the one-time token, which is weaker than the Unix `SO_PEERCRED` check. Idle and
clean TCP disconnects are normal and are not logged as request failures.

## Message envelope

```json
{"v":1,"id":7,"method":"session.prompt","params":{...}}
```

Response:

```json
{"v":1,"id":7,"ok":true,"result":{...}}
```

Error:

```json
{"v":1,"id":7,"ok":false,"error":{"code":"DENIED","message":"approval required"}}
```

Notification:

```json
{"v":1,"event":"permission.request","data":{...}}
```

## Method groups

- Health: `health`, `capabilities`, `shutdown`
- Neovim: `nvim.status`, `nvim.attach`, `nvim.detach`
- OpenCode: `opencode.project`, `opencode.session.create`, `opencode.prompt`,
  `opencode.diff`, `opencode.permission.reply`
- Terminals: `terminal.create`, `terminal.input`, `terminal.resize`,
  `terminal.close`
- Processes: `process.run`, `process.cancel`, `process.status`
- Filesystem: `fs.list`, `fs.read`, `fs.write` (approval-gated)
- Configuration: `config.get`, `config.set`, `provider.list`

## Security rules

- `HELLO` token is generated per GUI attach and invalidated on detach.
- `fs.*` paths are resolved under an approved project root; `..` is rejected.
- `process.run` commands are allow-listed; shell metacharacters are rejected
  unless the user approved the exact command string.
- `opencode.permission.reply` is the only way to approve an AI tool action.
- Logs record method names and error codes, never credentials or full file data.

## Implemented control plane

- `tools/demilvim_ipc.py` — supervisor-owned abstract AF_UNIX server with
  loopback-only TCP fallback when Android SELinux denies the abstract socket.
- `tools/ipc_client_test.py` — end-to-end protocol test.
- `neovide/src/ipc/secure.rs` — Rust framing helpers and Android client.
- `start-termux-neovide.sh` — starts/restarts the server and publishes the
  token file at `/sdcard/Download/demilvim-ipc.json`. The runtime status file
  gains an `ipc` boolean once the updated supervisor is running.

Registered methods:

| Method | Status |
| --- | --- |
| `HELLO` | one-time token auth; rotates the token after success |
| `health` | implemented |
| `capabilities` | implemented |
| `nvim.status` | implemented via supervised Neovim RPC |
| `opencode.project`, `opencode.session.create`, `opencode.prompt`, `opencode.diff`, `opencode.permission.requests`, `opencode.permission.reply`, `opencode.config`, `opencode.providers` | implemented through `tools/opencode_bridge.py` |
| `shutdown` | returns `NOT_IMPLEMENTED` (supervisor owns shutdown) |

The allowlist is the Termux UID plus the UID of `dev.neovide.android`, resolved
at supervisor startup. On AF_UNIX connections, `SO_PEERCRED` is checked before
any frame is read. On TCP connections, transport identity is unavailable, so
the rotating token and loopback-only bind are the only boundary. Frames larger
than 1 MiB are rejected with `FRAME_TOO_LARGE`.

Run the combined test with:

```sh
python3 tools/ipc_client_test.py
```

It verifies bad-token rejection, token rotation, successful HELLO, health,
capabilities, `nvim.status`, unknown-method errors, frame limits, and peer UID
denial using a second server configured with an impossible UID. Set
`DEMILVIM_TEST_OPENCODE=1` to also start an isolated `opencode serve` and verify
`opencode.project`/`opencode.providers`.

The OpenCode bridge keeps the generated serve password only in process memory,
injects it into `opencode api` children, and redacts it from errors. Logs record
method names and error codes, never credentials or full payloads.

## Still not implemented

`terminal.*`, `process.*`, `fs.*`, and generic `config.*` method groups are not
wired yet. The OpenCode approval UI is not implemented: `permission.reply` is an
API method only, so no AI action may be approved automatically. Editing still
uses the Neovim TCP channel. Do not claim full Phase 4 IPC until those groups
and their approval gates are tested.
