-- OpenCode as a live agent inside Neovide.
--
-- The main agent is one persistent Snacks terminal running `opencode` in the
-- project root. Menus can show it and send prompts into the live TUI, so a
-- touch-only user never needs a hardware keyboard, mouse, or shell command.

local M = {}

local AGENT_COUNT = 42

local function project_root()
  local buf = vim.api.nvim_buf_get_name(0)
  local start = buf ~= "" and vim.fn.fnamemodify(buf, ":h") or vim.fn.getcwd()
  local found = vim.fs.find({
    "Makefile", "makefile", "CMakeLists.txt", "Cargo.toml", "go.mod",
    "package.json", "pyproject.toml", ".git",
  }, { upward = true, path = start, type = "file" })
  return #found > 0 and vim.fn.fnamemodify(found[1], ":h") or vim.fn.getcwd()
end

local function one_shot(cmd, title)
  Snacks.terminal.toggle(cmd, {
    cwd = project_root(),
    interactive = false,
    win = { title = title },
  })
end

local function agent_win(opts)
  opts = opts or {}
  local term, created = Snacks.terminal.get(opts.cmd or "opencode", {
    cwd = opts.cwd or project_root(),
    count = AGENT_COUNT,
    interactive = true,
    win = { title = opts.title or "OpenCode Agent" },
  })
  -- Let the Android touch scroll handler send PageUp/PageDown into the live
  -- OpenCode TUI instead of trying to scroll terminal scrollback.
  if term and term.buf then
    vim.b[term.buf].opencode_agent = true
  end
  return term, created
end

local function show_agent(opts)
  local term, created = agent_win(opts)
  if not created then
    term:show()
    term:focus()
  end
  return term, created
end

function M.toggle(opts)
  local term, created = agent_win(opts)
  if not created then
    term:toggle()
  end
end

function M.auto()
  M.toggle({ cmd = "opencode --auto", title = "OpenCode Agent · Auto" })
end

function M.continue()
  M.toggle({ cmd = "opencode -c", title = "OpenCode · Continue" })
end

function M.send(text, opts)
  if not text or text == "" then
    return
  end
  local term, created = show_agent(opts)
  vim.defer_fn(function()
    if not vim.api.nvim_buf_is_valid(term.buf) then
      return
    end
    local job = vim.b[term.buf].terminal_job_id
    if not job then
      vim.notify("OpenCode terminal is not ready yet", vim.log.levels.WARN)
      return
    end
    vim.fn.jobsend(job, text .. "\r")
    vim.schedule(function()
      pcall(vim.cmd, "startinsert")
    end)
  end, created and 500 or 80)
end

function M.prompt()
  -- vim.fn.input() blocks Neovim's main loop, which also serves the RPC channel
  -- the Android GUI uses for input and rendering. Use a callback-based dialog.
  local function submit(text)
    vim.cmd("redraw")
    if text and text ~= "" then
      M.send(text)
    end
  end
  if _G.Snacks and Snacks.input then
    Snacks.input({ prompt = "OpenCode prompt: " }, submit)
  else
    vim.ui.input({ prompt = "OpenCode prompt: " }, submit)
  end
end

function M.file()
  local file = vim.fn.expand("%:p:~")
  local line = vim.fn.line(".")
  local ft = vim.bo.filetype
  if file == "" then
    vim.notify("Open a file first", vim.log.levels.WARN)
    return
  end
  M.send(string.format(
    "Briefly explain %s (%s), focusing on line %d. Then suggest one concrete improvement.",
    file, ft, line
  ))
end

function M.selection(line1, line2)
  local lines = vim.api.nvim_buf_get_lines(0, line1 - 1, line2, false)
  local text = table.concat(lines, "\n")
  if #text > 6000 then
    text = text:sub(1, 6000) .. "\n…(selection truncated)"
  end
  local file = vim.fn.expand("%:p:~")
  M.send("Review this selection from " .. file .. ":\n\n" .. text ..
    "\n\nPoint out bugs and suggest a tighter version.")
end

function M.diagnostics()
  local diags = vim.diagnostic.get(0)
  if #diags == 0 then
    vim.notify("No diagnostics in this buffer", vim.log.levels.INFO)
    return
  end
  local names = {
    [vim.diagnostic.severity.ERROR] = "ERROR",
    [vim.diagnostic.severity.WARN] = "WARN",
    [vim.diagnostic.severity.INFO] = "INFO",
    [vim.diagnostic.severity.HINT] = "HINT",
  }
  local items = {}
  for _, d in ipairs(diags) do
    table.insert(items, string.format("%d:%d %s: %s",
      d.lnum + 1, d.col + 1, names[d.severity] or "DIAG", d.message))
  end
  M.send("Fix these diagnostics in " .. vim.fn.expand("%:p:~") ..
    ". Keep the change minimal and explain it:\n\n" .. table.concat(items, "\n"))
end

function M.sessions()
  local root = project_root()
  local cmd = "cd " .. vim.fn.shellescape(root)
    .. " && opencode session list --format json -n 100"
  local out = {}
  vim.fn.jobstart({ "sh", "-c", cmd }, {
    stdout_buffered = true,
    on_stdout = function(_, data)
      if data then
        vim.list_extend(out, data)
      end
    end,
    on_exit = function(_, code)
      vim.schedule(function()
        if code ~= 0 then
          vim.notify("Could not list OpenCode sessions", vim.log.levels.WARN)
          return
        end
        local raw = table.concat(out, "\n")
        local ok, sessions = pcall(vim.json.decode, raw)
        if not ok or type(sessions) ~= "table" or #sessions == 0 then
          vim.notify("No OpenCode sessions in this project", vim.log.levels.INFO)
          return
        end
        vim.ui.select(sessions, {
          prompt = "OpenCode session",
          format_item = function(session)
            return (session.title or session.id) .. "  " .. tostring(session.id):sub(1, 12)
          end,
        }, function(session)
          if not session then
            return
          end
          Snacks.terminal.toggle("opencode -s " .. vim.fn.shellescape(session.id), {
            cwd = root,
            interactive = true,
            win = { title = "OpenCode · " .. (session.title or "Session") },
          })
        end)
      end)
    end,
  })
end

function M.stop()
  local term = agent_win()
  local job = vim.b[term.buf].terminal_job_id
  if job then
    vim.fn.jobsend(job, "\3")
    vim.notify("OpenCode task interrupted", vim.log.levels.INFO)
  else
    vim.notify("OpenCode terminal is not running", vim.log.levels.WARN)
  end
end

function M.help()
  one_shot("opencode --help", "OpenCode Help")
end

_G.DemilVimOpenCode = M

vim.api.nvim_create_user_command("OpenCodeAgent", function()
  M.toggle()
end, { bar = true, force = true })

vim.api.nvim_create_user_command("OpenCodeAgentAuto", function()
  M.auto()
end, { bar = true, force = true })

vim.api.nvim_create_user_command("OpenCodeContinue", function()
  M.continue()
end, { bar = true, force = true })

vim.api.nvim_create_user_command("OpenCodePrompt", function()
  M.prompt()
end, { bar = true, force = true })

vim.api.nvim_create_user_command("OpenCodeFile", function()
  M.file()
end, { bar = true, force = true })

vim.api.nvim_create_user_command("OpenCodeSelection", function(opts)
  M.selection(opts.line1, opts.line2)
end, { range = true, bar = true, force = true })

vim.api.nvim_create_user_command("OpenCodeDiagnostics", function()
  M.diagnostics()
end, { bar = true, force = true })

vim.api.nvim_create_user_command("OpenCodeSessions", function()
  M.sessions()
end, { bar = true, force = true })

vim.api.nvim_create_user_command("OpenCodeStop", function()
  M.stop()
end, { bar = true, force = true })

vim.api.nvim_create_user_command("OpenCodeHelp", function()
  M.help()
end, { bar = true, force = true })

return {}
