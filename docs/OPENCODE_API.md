# OpenCode API bridge notes

Probed with `tools/opencode_api_probe.py` against `opencode v2.3.2`.

## Authentication

`opencode serve --hostname 127.0.0.1 --port N` prints:

```text
server listening on http://127.0.0.1:N
server password <generated>
```

The CLI expects that generated password in `OPENCODE_PASSWORD`. The password in
`~/.config/opencode/service.json` belongs to the background service, not to a
standalone `serve` instance. Never commit either value.

## Relevant operation IDs

- Project: `project.list`, `project.update`
- Session lifecycle: `session.create`, `session.get`, `session.list`,
  `session.active`, `session.remove`, `session.fork`, `session.move`,
  `session.update`, `session.command`, `session.generate`
- Prompts: `session.prompt`, `session.message.list`, `session.message.get`,
  `session.interrupt`, `session.inbox.list`, `session.inbox.update`
- Context and diffs: `session.context`, `session.diff`, `session.view`,
  `session.environment`, `session.revert.clear`, `session.revert.stage`,
  `session.revert.commit`
- Permissions: `permission.request.list`, `permission.saved.list`,
  `permission.saved.update`, `session.permission.list`,
  `session.permission.reply`
- PTY: `pty.create`, `pty.connect`, `pty.connect.token`, `pty.read` equivalent
  via `experimental.persistentPty.read`, `pty.list`, `pty.remove`
- Filesystem: `fs.list`, `fs.read`, `fs.find`, `experimental.fs.write`
- Config/models: `config.get`, `model.list`, `model.default`, `provider.list`,
  `agent.list`, `command.list`
- Events: `event.subscribe`

## Minimal bridge sequence

1. Supervisor starts `opencode serve` bound to `127.0.0.1` with a fresh password.
2. GUI asks the supervisor for a short-lived connection token; it never reads
   the service password file directly.
3. `session.create` with the active project directory.
4. `session.prompt` with attached file paths from the editor.
5. Stream `event.subscribe` into an IDE diff/approval panel.
6. On `permission.request.list`, show an explicit approve/deny dialog.
7. `session.diff` renders proposed changes; only `experimental.fs.write` after
   approval.

## Not yet implemented

The current app uses the OpenCode TUI inside a Snacks terminal. The API bridge
above is the Phase 7 target and must be tested end-to-end before being claimed.
