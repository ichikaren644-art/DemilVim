-- A touch-friendly command box for ':'. LazyVim's Noice default already uses
-- a centered popup; this makes it wider, titled, and theme-derived.

-- Neovide attaches with ext_cmdline/ext_messages, then releases them after
-- startup messages flush. Noice decides its handlers at VeryLazy, before that
-- release, so it silently disables the cmdline UI. Retry the attach only while
-- those extensions are actually free; never spin forever if this UI keeps
-- ownership of them.
local function gui_extensions_busy()
  for _, ui in ipairs(vim.api.nvim_list_uis()) do
    if ui.ext_cmdline or ui.ext_messages then
      return true
    end
  end
  return false
end

local attempts = 0
local function ensure_noice_cmdline()
  attempts = attempts + 1
  if attempts > 25 then
    return false
  end
  local ok, ui = pcall(require, "noice.ui")
  if not ok then
    vim.defer_fn(ensure_noice_cmdline, 200)
    return false
  end
  if ui._attached ~= true or ui._handlers.cmdline == false then
    if gui_extensions_busy() then
      vim.defer_fn(ensure_noice_cmdline, 200)
      return false
    end
    local disabled = pcall(ui.disable)
    local enabled = disabled and pcall(ui.enable)
    local current = require("noice.ui")
    if not enabled or current._attached ~= true or current._handlers.cmdline == false then
      vim.defer_fn(ensure_noice_cmdline, 200)
      return false
    end
  end
  return true
end

-- Neovide calls this after every UI attach, including reconnects after the
-- Android process was recreated.
_G.DemilVimEnsureNoiceCmdline = function()
  attempts = 0
  vim.defer_fn(ensure_noice_cmdline, 100)
end

vim.api.nvim_create_autocmd("User", {
  pattern = "VeryLazy",
  once = true,
  callback = function()
    _G.DemilVimEnsureNoiceCmdline()
  end,
})

return {
  "folke/noice.nvim",
  opts = {
    cmdline = {
      enabled = true,
      view = "cmdline_popup",
      format = {
        cmdline = { pattern = "^:", icon = "", title = " COMMAND ", lang = "vim" },
        -- Search gets its own popup so / and ? never reuse the command box.
        search_down = {
          kind = "search", pattern = "^/", icon = " ", title = " SEARCH ",
          lang = "regex", view = "cmdline_popup_search",
        },
        search_up = {
          kind = "search", pattern = "^%?", icon = " ", title = " SEARCH ",
          lang = "regex", view = "cmdline_popup_search",
        },
      },
    },
    views = {
      cmdline_popup = {
        backend = "popup",
        relative = "editor",
        position = { row = 2, col = "50%" },
        size = {
          width = "auto",
          min_width = 46,
          max_width = 96,
          height = "auto",
        },
        border = {
          style = "rounded",
          padding = { 0, 2 },
        },
        win_options = {
          winhighlight = {
            Normal = "NoiceCmdlinePopup",
            FloatBorder = "NoiceCmdlinePopupBorder",
            FloatTitle = "NoiceCmdlinePopupTitle",
          },
        },
        zindex = 300,
      },
      cmdline_popup_search = {
        backend = "popup",
        relative = "editor",
        position = { row = 2, col = "50%" },
        size = {
          width = "auto",
          min_width = 32,
          max_width = 72,
          height = "auto",
        },
        border = {
          style = "rounded",
          padding = { 0, 2 },
        },
        win_options = {
          winhighlight = {
            Normal = "NoiceCmdlinePopup",
            FloatBorder = "NoiceCmdlinePopupBorder",
            FloatTitle = "NoiceCmdlinePopupTitle",
          },
        },
        zindex = 301,
      },
      cmdline_popupmenu = {
        position = { row = 5, col = "50%" },
        size = { width = 60, max_height = 14 },
        border = { style = "rounded", padding = { 0, 1 } },
      },
    },
  },
}
