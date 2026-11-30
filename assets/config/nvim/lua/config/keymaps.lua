-- Keymaps are automatically loaded on the VeryLazy event.
-- Touch-first layout: every action is reachable from <Space> menus, and the
-- only non-leader mapping is the insert-mode `jk` exit below.

-- This nvim is also used as the Neovide server. Closing the GUI must detach
-- the UI, not kill the server, so `:qa` only closes Neovide.
vim.g.neovide_detach_on_quit = "always_detach"
vim.g.neovide_confirm_quit = false

vim.api.nvim_create_user_command("NeovideDetach", function()
  local channel = vim.g.neovide_channel_id
  if channel ~= nil and channel ~= 0 then
    -- Tell the GUI this EOF is deliberate before the channel closes. The GUI
    -- will quit; the Termux server stays alive and accepts the next attach.
    pcall(vim.rpcnotify, channel, "neovide.detach_intent")
    pcall(vim.fn.chanclose, channel)
  else
    -- Never fall through to :qa!: this Neovim is the Termux server that the
    -- next Neovide launch attaches to. Detaching with no UI is already done.
    vim.notify("Neovide is already disconnected", vim.log.levels.INFO)
  end
end, { bar = true })

-- Touch quit must detach the GUI, never quit the Termux server. LazyVim's
-- default <leader>qq runs :qa, which can shut the server down and make the next
-- launch fail; map it to an explicit detach instead.
local detach_all_commands = {
  qa = true, qall = true, quitall = true,
  ["qa!"] = true, ["qall!"] = true, ["quitall!"] = true,
}
local single_window_commands = {
  q = true, quit = true,
  ["q!"] = true, ["quit!"] = true,
}

-- LazyVim installs its own <leader>qq on VeryLazy. Apply these maps at startup
-- for immediate protection and again after VeryLazy so its default cannot win.
local function install_quit_maps()
  vim.keymap.set("n", "<leader>qq", "<cmd>NeovideDetach<cr>", { desc = "Disconnect UI" })
  vim.keymap.set("c", "<CR>", function()
    if vim.fn.getcmdtype() ~= ":" then
      return "<CR>"
    end
    local line = vim.fn.getcmdline():gsub("^%s+", ""):gsub("%s+$", "")
    -- Never let the builtin quit commands stop the Termux server. Even with no
    -- attached GUI, NeovideDetach is a safe no-op; a real :q/:qa would kill the
    -- server that the next launch needs.
    if detach_all_commands[line]
        or (single_window_commands[line] and vim.fn.winnr("$") == 1) then
      vim.fn.setcmdline("NeovideDetach")
    end
    return "<CR>"
  end, { expr = true, silent = true })
end

install_quit_maps()
vim.api.nvim_create_autocmd("User", {
  pattern = "VeryLazy",
  callback = install_quit_maps,
})

-- Redo: Neovim's default is <C-r> in normal mode.
vim.keymap.set("n", "U", "<cmd>redo<cr>", { desc = "Redo" })

-- Terminal mode must stay transparent: no Space/leader mappings here, or
-- typing a normal OpenCode prompt with spaces would hijack keys or stall.
vim.keymap.set("t", "<Esc>", "<C-\\><C-n>", { nowait = true, desc = "Leave terminal mode" })
-- ':' must stay literal inside OpenCode/shell so it can be typed normally.
-- Press ESC once, then ':' to get Neovim's command line bar.

-- Keep the touch-friendly 800ms leader timeout everywhere except terminal
-- input, where any prefix wait is felt as typing lag.
vim.api.nvim_create_autocmd("TermEnter", {
  callback = function()
    vim.g.demilvim_normal_timeoutlen = vim.g.demilvim_normal_timeoutlen or vim.o.timeoutlen
    vim.o.timeoutlen = 120
  end,
})
vim.api.nvim_create_autocmd("TermLeave", {
  callback = function()
    vim.o.timeoutlen = vim.g.demilvim_normal_timeoutlen or 800
  end,
})

-- A touch swipe leaves terminal input mode so scrollback can move. Tapping the
-- terminal resumes input without any Ctrl/Esc chord. Snacks installs a
-- buffer-local "double ESC" mapping after TermOpen, so re-assert single-ESC on
-- this buffer once Snacks has finished setting up. ':' is deliberately left
-- alone so it remains usable as a real character inside OpenCode/shell.
vim.api.nvim_create_autocmd("TermOpen", {
  callback = function(event)
    vim.keymap.set("n", "<LeftMouse>", "<cmd>startinsert<cr>", {
      buffer = event.buf,
      desc = "Resume Terminal",
    })
    vim.defer_fn(function()
      if not vim.api.nvim_buf_is_valid(event.buf) then
        return
      end
      vim.keymap.set("t", "<Esc>", "<C-\\><C-n>", {
        buffer = event.buf, nowait = true, desc = "Leave terminal mode",
      })
    end, 100)
  end,
})

-- Snacks creates a new floating dashboard on every call. Without this guard,
-- repeated <leader>; presses stack dashboard windows over the editor and a
-- later "new file" opens inside one of the stale floats.
local function dashboard_windows()
  local wins = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      if vim.bo[buf].filetype == "snacks_dashboard" then
        table.insert(wins, win)
      end
    end
  end
  return wins
end

function _G.DemilVimCloseDashboards()
  for _, win in ipairs(dashboard_windows()) do
    pcall(vim.api.nvim_win_close, win, true)
  end
end

vim.keymap.set("n", "<leader>;", function()
  local wins = dashboard_windows()
  if #wins > 0 then
    -- Focus the existing dashboard and discard any older duplicates.
    local keep = wins[1]
    for _, win in ipairs(wins) do
      if win ~= keep then
        pcall(vim.api.nvim_win_close, win, true)
      end
    end
    pcall(vim.api.nvim_set_current_win, keep)
    return
  end

  -- Open from a normal editor window so dashboard actions (new file, picker,
  -- split) land in the editor instead of floating above the OpenCode terminal.
  local cur = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_config(cur).relative ~= "" then
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative == "" then
        vim.api.nvim_set_current_win(win)
        break
      end
    end
  end
  Snacks.dashboard()
end, { desc = "Open/Focus Dashboard" })

-- ------------------------------------------------------------ insert exit
-- `jj` would collide with held-key repeat (j holds spam j), so use `jk`.
-- A timer avoids Neovim's mapping timeout: j and k are inserted immediately,
-- but j followed by k within 700ms deletes the j and leaves Insert mode.
local jk_window = 700
local last_j = 0
local now_ms = (vim.uv or vim.loop).now

vim.on_key(function(key)
  if vim.api.nvim_get_mode().mode ~= "i" then
    last_j = 0
    return
  end
  if key == "j" then
    last_j = now_ms()
  elseif key ~= "k" then
    -- Any other typed key breaks the jk pair.
    last_j = 0
  end
end, vim.api.nvim_create_namespace("demilvim_touch_jk"))

vim.keymap.set("i", "k", function()
  local hit = last_j > 0 and now_ms() - last_j <= jk_window
  if hit then
    last_j = 0
    return "<BS><Esc>"
  end
  return "k"
end, { expr = true, desc = "Exit Insert (jk)" })

-- ---------------------------------------------------------------- helpers
local function project_root()
  local buf = vim.api.nvim_buf_get_name(0)
  local start = buf ~= "" and vim.fn.fnamemodify(buf, ":h") or vim.fn.getcwd()
  local found = vim.fs.find({
    "Makefile", "makefile", "CMakeLists.txt", "Cargo.toml", "go.mod",
    "package.json", "pyproject.toml", ".git",
  }, { upward = true, path = start, type = "file" })
  return #found > 0 and vim.fn.fnamemodify(found[1], ":h") or vim.fn.getcwd()
end

local function py_cmd()
  local root = project_root()
  return vim.fn.filereadable(root .. "/.venv/bin/python") == 1
      and root .. "/.venv/bin/python"
    or "python3"
end

-- Shared terminal for every run command. interactive=false keeps short-lived
-- command output on screen instead of closing the terminal on exit.
local function dev_term(cmd, title)
  Snacks.terminal.toggle(cmd, {
    cwd = project_root(),
    interactive = false,
    win = { title = title },
  })
end

local function save_source()
  vim.cmd("write")
  return vim.fn.expand("%:p")
end

local function run_python()
  dev_term(py_cmd() .. " " .. vim.fn.shellescape(save_source()), "Python")
end

local function run_c()
  if vim.bo.filetype ~= "c" then
    vim.notify("Not a C file", vim.log.levels.WARN)
    return
  end
  local source = save_source()
  local output = vim.fn.expand("%:p:r")
  dev_term(
    "clang -std=c17 -O2 " .. vim.fn.shellescape(source)
      .. " -o " .. vim.fn.shellescape(output)
      .. " && " .. vim.fn.shellescape(output),
    "C"
  )
end

local function run_cpp()
  if vim.bo.filetype ~= "cpp" then
    vim.notify("Not a C++ file", vim.log.levels.WARN)
    return
  end
  local source = save_source()
  local output = vim.fn.expand("%:p:r")
  dev_term(
    "clang++ -std=c++20 -O2 " .. vim.fn.shellescape(source)
      .. " -o " .. vim.fn.shellescape(output)
      .. " && " .. vim.fn.shellescape(output),
    "C++"
  )
end

local function run_other_file()
  local ft = vim.bo.filetype
  local runners = {
    javascript = "node",
    typescript = "npx tsx",
    sh = "sh",
    bash = "bash",
    go = "go run",
    lua = "lua",
  }
  local runner = runners[ft]
  if not runner then
    vim.notify("No touch runner for " .. (ft ~= "" and ft or "this filetype"), vim.log.levels.WARN)
    return
  end
  dev_term(runner .. " " .. vim.fn.shellescape(save_source()), ft)
end

local function run_current_file()
  local ft = vim.bo.filetype
  if ft == "python" then
    run_python()
  elseif ft == "cpp" then
    run_cpp()
  elseif ft == "c" then
    run_c()
  else
    run_other_file()
  end
end

local function run_project()
  local root = project_root()
  local qroot = vim.fn.shellescape(root)
  local function has(name)
    return vim.fn.filereadable(root .. "/" .. name) == 1
  end

  if has("Makefile") or has("makefile") then
    dev_term("make -C " .. qroot, "Make")
  elseif has("CMakeLists.txt") then
    local build = vim.fn.shellescape(root .. "/build")
    dev_term("cmake -S " .. qroot .. " -B " .. build .. " && cmake --build " .. build, "CMake")
  elseif has("Cargo.toml") then
    dev_term("cargo run --manifest-path " .. vim.fn.shellescape(root .. "/Cargo.toml"), "Cargo")
  elseif has("go.mod") then
    dev_term("cd " .. qroot .. " && go run .", "Go")
  elseif has("package.json") then
    local scripts = {}
    local ok, lines = pcall(vim.fn.readfile, root .. "/package.json")
    if ok then
      local decoded = vim.json.decode(table.concat(lines, "\n"), { luanil = { object = true } })
      scripts = (decoded and decoded.scripts) or {}
    end
    local script = scripts.dev and "dev" or scripts.start and "start"
    if script then
      dev_term("npm run " .. script .. " --prefix " .. qroot, "npm")
    else
      dev_term("cd " .. qroot .. " && npm install && npm start", "npm")
    end
  elseif has("pyproject.toml") then
    local entry = has("main.py") and "main.py" or has("app.py") and "app.py"
    if entry then
      dev_term(py_cmd() .. " " .. vim.fn.shellescape(root .. "/" .. entry), "Python Project")
    else
      dev_term("cd " .. qroot .. " && exec $SHELL", "Project")
    end
  else
    vim.notify("No project runner found. Open a Makefile, Cargo.toml, go.mod, package.json or pyproject.toml project.", vim.log.levels.WARN)
  end
end

-- ----------------------------------------------------------- files / picker
-- LazyVim already owns: <leader>ff (files), <leader>sg (grep),
-- <leader>fr (recent), <leader>e (explorer) and <leader>sk (keymap picker).
-- The Snacks backend for those is registered in lua/plugins/touch_ui.lua.

-- ------------------------------------------------------------------ buffers
vim.keymap.set("n", "<leader>bn", "<cmd>bnext<cr>", { desc = "Next Buffer" })
vim.keymap.set("n", "<leader>bp", "<cmd>bprevious<cr>", { desc = "Previous Buffer" })
vim.keymap.set("n", "<leader>bc", function()
  Snacks.bufdelete()
end, { desc = "Close Buffer" })
vim.keymap.set("n", "<leader>bs", function()
  Snacks.picker.buffers()
end, { desc = "Buffer Picker" })

-- --------------------------------------------------------- windows / splits
local function wincmd(direction)
  return function()
    vim.cmd("wincmd " .. direction)
  end
end

vim.keymap.set("n", "<leader>wh", wincmd("h"), { desc = "Go to Left Window" })
vim.keymap.set("n", "<leader>wj", wincmd("j"), { desc = "Go to Lower Window" })
vim.keymap.set("n", "<leader>wk", wincmd("k"), { desc = "Go to Upper Window" })
vim.keymap.set("n", "<leader>wl", wincmd("l"), { desc = "Go to Right Window" })
vim.keymap.set("n", "<leader>ws", "<cmd>split<cr>", { desc = "Split Below" })
vim.keymap.set("n", "<leader>wv", "<cmd>vsplit<cr>", { desc = "Split Right" })
vim.keymap.set("n", "<leader>wd", function()
  -- Closing the final UI window detaches Neovide but keeps the Termux server.
  if vim.fn.winnr("$") == 1 then
    vim.cmd("NeovideDetach")
  else
    vim.cmd("close")
  end
end, { desc = "Close Window" })

-- ------------------------------------------------------------- code / LSP
local function goto_definition()
  if Snacks.picker and Snacks.picker.lsp_definitions then
    Snacks.picker.lsp_definitions()
  else
    vim.lsp.buf.definition()
  end
end

local function diagnostics_list()
  if Snacks.picker and Snacks.picker.diagnostics then
    Snacks.picker.diagnostics()
  else
    vim.diagnostic.setloclist()
  end
end

vim.keymap.set("n", "<leader>ch", vim.lsp.buf.hover, { desc = "Hover Docs" })
vim.keymap.set("n", "<leader>cg", goto_definition, { desc = "Go to Definition" })
vim.keymap.set("n", "<leader>cl", diagnostics_list, { desc = "Diagnostics List" })
-- LazyVim keeps <leader>ca (code action), <leader>cr (rename),
-- <leader>cd (line diagnostics), <leader>cf (format), gd and K.

-- ------------------------------------------------------------ agent / opencode
-- One persistent OpenCode TUI. Menus send prompts into it, so the agent is
-- usable from the virtual keyboard without ever opening a shell by hand.
vim.keymap.set("n", "<leader>aa", "<cmd>OpenCodeAgent<cr>", { desc = "OpenCode Agent (Toggle)" })
vim.keymap.set("n", "<leader>aA", "<cmd>OpenCodeAgentAuto<cr>", { desc = "OpenCode Agent (Auto Approve)" })
vim.keymap.set("n", "<leader>ac", "<cmd>OpenCodeContinue<cr>", { desc = "Continue OpenCode Session" })
vim.keymap.set("n", "<leader>ap", "<cmd>OpenCodePrompt<cr>", { desc = "Send OpenCode Prompt" })
vim.keymap.set("n", "<leader>af", "<cmd>OpenCodeFile<cr>", { desc = "Explain Current File" })
vim.keymap.set("x", "<leader>av", ":OpenCodeSelection<cr>", { desc = "Review Selection With OpenCode" })
vim.keymap.set("n", "<leader>ad", "<cmd>OpenCodeDiagnostics<cr>", { desc = "Fix Buffer Diagnostics" })
vim.keymap.set("n", "<leader>as", "<cmd>OpenCodeSessions<cr>", { desc = "OpenCode Sessions" })
vim.keymap.set("n", "<leader>ax", "<cmd>OpenCodeStop<cr>", { desc = "Stop OpenCode Task" })
vim.keymap.set("n", "<leader>a?", "<cmd>OpenCodeHelp<cr>", { desc = "OpenCode Help" })

-- --------------------------------------------------------- terminal and run
vim.keymap.set("n", "<leader>tt", function()
  Snacks.terminal.toggle(nil, { cwd = project_root() })
end, { desc = "Toggle Terminal" })

vim.keymap.set("n", "<leader>rf", run_current_file, { desc = "Run Current File" })
vim.keymap.set("n", "<leader>rb", run_project, { desc = "Build / Run Project" })

-- Keep the existing one-key-per-language runners as menu alternatives.
vim.keymap.set("n", "<leader>rp", run_python, { desc = "Run Python File" })
vim.keymap.set("n", "<leader>rc", run_c, { desc = "Compile and Run C" })
vim.keymap.set("n", "<leader>rr", run_cpp, { desc = "Compile and Run C++" })

vim.keymap.set("n", "<leader>rF", function()
  dev_term("npm run dev", "Frontend")
end, { desc = "Run Frontend (Vite)" })
vim.keymap.set("n", "<leader>rB", function()
  dev_term(py_cmd() .. " -m uvicorn backend.main:app --reload --host 0.0.0.0 --port 8000", "Backend")
end, { desc = "Run Backend (FastAPI)" })
vim.keymap.set("n", "<leader>rT", function()
  dev_term(py_cmd() .. " -m pytest -q", "Tests")
end, { desc = "Run Python Tests" })
vim.keymap.set("n", "<leader>rP", function()
  dev_term("npm run typecheck", "Typecheck")
end, { desc = "Typecheck TypeScript" })
vim.keymap.set("n", "<leader>rL", function()
  dev_term("npm run lint", "ESLint")
end, { desc = "Lint Frontend" })
vim.keymap.set("n", "<leader>rO", function()
  vim.fn.system({ "termux-open-url", "http://localhost:5173" })
end, { desc = "Open App in Browser" })
vim.keymap.set("n", "<leader>rQ", function()
  vim.fn.system({ "sh", "-c", "pkill -f 'vite' 2>/dev/null; pkill -f 'uvicorn' 2>/dev/null; true" })
  vim.notify("Dev servers stopped", vim.log.levels.INFO)
end, { desc = "Stop Dev Servers" })

-- ---------------------------------------------------------------- security
local SEC = vim.fn.expand("~/projects/security-lab")

vim.keymap.set("n", "<leader>sR", function()
  dev_term(py_cmd() .. " " .. vim.fn.shellescape(vim.fn.expand("%:p")), "Security Script")
end, { desc = "Run Security Script" })
vim.keymap.set("n", "<leader>sH", function()
  Snacks.input({ prompt = "URL: ", default = "https://" }, function(url)
    if url and url ~= "" then
      dev_term(py_cmd() .. " " .. vim.fn.shellescape(SEC .. "/scripts/headers.py") .. " " .. vim.fn.shellescape(url), "Headers")
    end
  end)
end, { desc = "Check HTTP Security Headers" })
vim.keymap.set("n", "<leader>sN", function()
  Snacks.input({ prompt = "nmap target: " }, function(target)
    if target and target ~= "" then
      dev_term("nmap -sV -T4 " .. vim.fn.shellescape(target), "Nmap")
    end
  end)
end, { desc = "nmap -sV scan" })
vim.keymap.set("n", "<leader>sL", function()
  dev_term("cd " .. vim.fn.shellescape(SEC) .. " && exec $SHELL", "Security Lab")
end, { desc = "Open Security Lab Terminal" })
vim.keymap.set("n", "<leader>sK", function()
  Snacks.terminal.toggle("proot-distro login --user analyst kali-rolling", {
    cwd = SEC,
    interactive = true,
    win = { title = "Kali Linux" },
  })
end, { desc = "Open Kali Linux Shell" })
-- <leader>sk stays with LazyVim's keymap picker for discoverability.
vim.keymap.set("n", "<leader>sx", function()
  Snacks.input({ prompt = "Kali command: " }, function(cmd)
    if cmd and cmd ~= "" then
      dev_term("proot-distro login --user analyst kali-rolling -- " .. cmd, "Kali Tool")
    end
  end)
end, { desc = "Run Tool Inside Kali" })
vim.keymap.set("n", "<leader>s?", function()
  vim.cmd("edit " .. vim.fn.fnameescape(SEC .. "/tools/CHEATSHEET.md"))
end, { desc = "Open Security Tool Cheatsheet" })
