-- DemilVim Android rice: a touch-IDE identity layered on top of Vague.
-- No hardware keyboard or mouse is assumed. Everything important is reachable
-- from the on-screen KEY button, the Space menu, or a dashboard key.

-- Fallbacks are only used before the first colorscheme has applied. Every
-- Android highlight is derived from the active colorscheme so the dashboard,
-- menus, statusline and Android chrome all move together.
local FALLBACK = {
  bg = "#11151c",
  float = "#171d28",
  alt = "#1d2533",
  border = "#30465f",
  text = "#d9e3f2",
  dim = "#72849c",
  lime = "#a4e86b",
  mint = "#72e6c3",
  sky = "#79d7ff",
  amber = "#ffc76b",
  pink = "#ff8fbe",
  purple = "#c8a7ff",
}

local function hl_color(group, attribute, fallback)
  local ok, value = pcall(vim.fn.synIDattr, vim.fn.hlID(group), attribute)
  if not ok or type(value) ~= "string" then
    return fallback
  end
  value = value:lower()
  if value == "" or value == "none" or value == "-1" then
    return fallback
  end
  return value
end

local function palette()
  local bg = hl_color("Normal", "bg", FALLBACK.bg)
  local text = hl_color("Normal", "fg", FALLBACK.text)
  return {
    bg = bg,
    text = text,
    float = hl_color("NormalFloat", "bg", hl_color("Pmenu", "bg", FALLBACK.float)),
    alt = hl_color("PmenuSel", "bg", hl_color("CursorLine", "bg", FALLBACK.alt)),
    border = hl_color("FloatBorder", "fg", hl_color("Comment", "fg", FALLBACK.border)),
    dim = hl_color("Comment", "fg", FALLBACK.dim),
    lime = hl_color("Function", "fg", hl_color("Statement", "fg", FALLBACK.lime)),
    mint = hl_color("String", "fg", hl_color("Type", "fg", FALLBACK.mint)),
    sky = hl_color("Identifier", "fg", hl_color("Constant", "fg", FALLBACK.sky)),
    amber = hl_color("Number", "fg", hl_color("Float", "fg", FALLBACK.amber)),
    pink = hl_color("Special", "fg", FALLBACK.pink),
    purple = hl_color("Keyword", "fg", FALLBACK.purple),
  }
end

local rice_group = vim.api.nvim_create_augroup("DemilVimRice", { clear = true })

local function apply_highlights()
  local set = vim.api.nvim_set_hl
  local C = palette()

  set(0, "AndroidAccent", { fg = C.lime, bold = true })
  set(0, "AndroidMint", { fg = C.mint, bold = true })
  set(0, "AndroidSky", { fg = C.sky, bold = true })
  set(0, "AndroidAmber", { fg = C.amber, bold = true })
  set(0, "AndroidPink", { fg = C.pink, bold = true })
  set(0, "AndroidPurple", { fg = C.purple, bold = true })
  set(0, "AndroidDim", { fg = C.dim })

  -- Snacks dashboard: bright header, colored keys, readable footer.
  set(0, "SnacksDashboardNormal", { bg = C.bg, fg = C.text })
  set(0, "SnacksDashboardHeader", { fg = C.sky, bold = true })
  set(0, "SnacksDashboardIcon", { fg = C.amber })
  set(0, "SnacksDashboardKey", { fg = C.lime, bold = true })
  set(0, "SnacksDashboardDesc", { fg = C.text })
  set(0, "SnacksDashboardFile", { fg = C.mint })
  set(0, "SnacksDashboardDir", { fg = C.dim })
  set(0, "SnacksDashboardFooter", { fg = C.dim, italic = true })
  set(0, "SnacksDashboardSpecial", { fg = C.purple, bold = true })
  set(0, "SnacksDashboardTitle", { fg = C.sky, bold = true })

  -- Which-key is the main menu on a touch-only device.
  set(0, "WhichKeyNormal", { bg = C.float, fg = C.text })
  set(0, "WhichKeyBorder", { fg = C.border, bg = C.float })
  set(0, "WhichKeyTitle", { fg = C.sky, bg = C.float, bold = true })
  set(0, "WhichKeyGroup", { fg = C.lime, bold = true })
  set(0, "WhichKeyDesc", { fg = C.text })
  set(0, "WhichKeySeparator", { fg = C.amber })
  set(0, "WhichKey", { fg = C.lime, bold = true })
  set(0, "WhichKeyValue", { fg = C.dim })
  set(0, "WhichKeyIcon", { fg = C.amber })
  set(0, "WhichKeyIconAzure", { fg = C.sky })
  set(0, "WhichKeyIconBlue", { fg = C.sky })
  set(0, "WhichKeyIconCyan", { fg = C.mint })
  set(0, "WhichKeyIconGreen", { fg = C.lime })
  set(0, "WhichKeyIconGrey", { fg = C.dim })
  set(0, "WhichKeyIconOrange", { fg = C.amber })
  set(0, "WhichKeyIconPurple", { fg = C.purple })
  set(0, "WhichKeyIconRed", { fg = C.pink })
  set(0, "WhichKeyIconYellow", { fg = C.amber })

  -- Noice command box: theme-derived so it follows every colorscheme change.
  set(0, "NoiceCmdlinePopup", { bg = C.float, fg = C.text })
  set(0, "NoiceCmdlinePopupBorder", { fg = C.lime, bg = C.float })
  set(0, "NoiceCmdlinePopupTitle", { fg = C.sky, bg = C.float, bold = true })
  set(0, "NoiceCmdlineIcon", { fg = C.lime, bold = true })
  set(0, "NoiceCmdlinePrompt", { fg = C.sky, bold = true })
  set(0, "NoicePopupmenu", { bg = C.float, fg = C.text })
  set(0, "NoicePopupmenuBorder", { fg = C.border, bg = C.float })
  set(0, "NoicePopupmenuSelected", { bg = C.float, fg = C.lime, bold = true })
end

-- Reapply after colorschemes and after which-key fixes its own icon links.
vim.api.nvim_create_autocmd("ColorScheme", {
  group = rice_group,
  pattern = "*",
  callback = function()
    vim.defer_fn(apply_highlights, 5)
    vim.defer_fn(function()
      local ok, lualine = pcall(require, "lualine")
      if ok then
        -- Rebind lualine's generated palette to the new colorscheme.
        pcall(lualine.setup, { options = { theme = "auto" } })
      end
    end, 40)
  end,
})
vim.defer_fn(apply_highlights, 20)

vim.api.nvim_create_user_command("DemilVimRice", function()
  apply_highlights()
  vim.notify("DemilVim Android rice refreshed", vim.log.levels.INFO)
end, { bar = true, force = true })

-- A visible current line is useful when there is no mouse cursor to follow.
vim.opt.cursorline = true
vim.opt.cursorcolumn = false
vim.opt.fillchars:append({
  eob = " ",
  fold = "─",
  foldopen = "▾",
  foldclose = "▸",
})

local function detach()
  local channel = vim.g.neovide_channel_id
  if channel ~= nil and channel ~= 0 then
    pcall(vim.fn.chanclose, channel)
  else
    -- This Neovim is the Termux server; never kill it from a touch action.
    vim.notify("Neovide is already disconnected", vim.log.levels.INFO)
  end
end

local function leader_menu()
  -- Menus must not sit on top of a stale dashboard window.
  if _G.DemilVimCloseDashboards then
    _G.DemilVimCloseDashboards()
  end
  local ok, wk = pcall(require, "which-key")
  if ok then
    wk.show({ keys = "<leader>", loop = true })
  else
    vim.notify("Which-key is not loaded yet", vim.log.levels.WARN)
  end
end

local function open_agent()
  pcall(vim.cmd, "OpenCodeAgent")
end

local header = [[
╭────────────────────────────────╮
│  DEMIL VIM OS  · TOUCH EDITION │
│  Termux-linked · no mouse      │
╰────────────────────────────────╯
]]

local touch_keys = {
  { icon = " ", key = "f", desc = "Find Files", action = function() Snacks.picker.files() end },
  { icon = " ", key = "n", desc = "New File + Type", action = ":ene | startinsert" },
  { icon = " ", key = "g", desc = "Search Text", action = function() Snacks.picker.grep() end },
  { icon = "󰈔 ", key = "b", desc = "Buffers", action = function() Snacks.picker.buffers() end },
  { icon = " ", key = "a", desc = "OpenCode Agent", action = open_agent },
  { icon = "󰈔 ", key = "e", desc = "File Explorer", action = function() Snacks.explorer() end },
  { icon = "󰃤 ", key = "r", desc = "Run / Build Menu", action = leader_menu },
  { icon = " ", key = "w", desc = "Split Right", action = ":vsplit" },
  { icon = " ", key = "t", desc = "Terminal", action = function() Snacks.terminal.toggle(nil, { cwd = vim.fn.getcwd() }) end },
  { icon = " ", key = "?", desc = "All Menus", action = leader_menu },
  { icon = "󰈆 ", key = "q", desc = "Disconnect UI", action = detach },
}

return {
  {
    "snacks.nvim",
    opts = function(_, opts)
      opts.dashboard = vim.tbl_deep_extend("force", opts.dashboard or {}, {
        width = 52,
      })
      opts.dashboard.preset = vim.tbl_deep_extend("force", opts.dashboard.preset or {}, {
        header = header,
        keys = touch_keys,
      })
      opts.dashboard.sections = {
        { section = "header" },
        { section = "keys", gap = 1, padding = 1 },
        { footer = "  KEY/HIDE keyboard  ·  a Agent  ", padding = { 1, 1 } },
        { section = "startup" },
      }

      opts.picker = vim.tbl_deep_extend("force", opts.picker or {}, {
        prompt = "▸ ",
        layout = {
          preset = function()
            return vim.o.columns >= 110 and "default" or "vertical"
          end,
        },
        win = {
          input = {
            border = "rounded",
            title = "  DEMIL FIND  ",
            title_pos = "center",
          },
          list = {
            border = "rounded",
            title = " RESULTS ",
            title_pos = "center",
          },
        },
      })

      opts.terminal = vim.tbl_deep_extend("force", opts.terminal or {}, {
        win = {
          border = "rounded",
          title_pos = "center",
          wo = { winblend = 0 },
        },
      })
    end,
  },

  {
    "nvim-lualine/lualine.nvim",
    event = "VeryLazy",
    opts = function(_, opts)
      -- Let lualine follow the active colorscheme instead of carrying a fixed
      -- green/blue Android banner. Default sections keep the statusline quiet.
      opts.options = vim.tbl_deep_extend("force", opts.options or {}, {
        theme = "auto",
        component_separators = { left = "", right = "" },
        section_separators = { left = "", right = "" },
      })
      return opts
    end,
  },

  {
    "akinsho/bufferline.nvim",
    event = "VeryLazy",
    opts = function(_, opts)
      opts.options = vim.tbl_deep_extend("force", opts.options or {}, {
        separator_style = "round",
        diagnostics = "nvim_lsp",
        offsets = {
          {
            filetype = "snacks_dashboard",
            text = "DEMIL VIM OS · TOUCH IDE",
            highlight = "AndroidAccent",
            text_align = "center",
          },
        },
      })
    end,
  },
}
