-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here

-- Touch-first leaders. LazyVim defaults localleader to "\\"; override it here
-- because this user file is sourced immediately after LazyVim's defaults.
vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- Give which-key time to render and let a finger reach the next menu key.
-- The jk insert exit uses a real timer in keymaps.lua, so this longer value
-- never slows down normal typing or held-key repeat.
vim.opt.timeoutlen = 800
vim.opt.ttimeoutlen = 50

-- No scroll animations: animated scrolling feels laggy in a terminal.
vim.opt.smoothscroll = false
vim.opt.scrolloff = 5
vim.opt.updatetime = 200
-- A touch scroll should focus the window under the finger, not keep the
-- previous split focused while scrolling another one.
vim.opt.mousefocus = true

-- Touch is the pointer on Android. Keep mouse handling enabled so taps act as
-- clicks and short drags scroll instead of being swallowed as motion events.
vim.opt.mouse = "a"
vim.g.neovide_touch_deadzone = 4
vim.g.neovide_touch_drag_timeout = 0.12

-- Android kills Termux without warning, leaving stale .swp files behind.
-- On the next open Neovim shows an E325 "ATTENTION" prompt that blocks every
-- keymap (including <leader>e and <leader>ft). Disable swap files entirely.
vim.opt.swapfile = false
vim.opt.backup = false

-- Neovide on Android bundles JetBrainsMono Nerd Font and cannot use system
-- fonts, so request the glyphs explicitly instead of falling back to text icons.
vim.g.have_nerd_font = true
vim.opt.guifont = "JetBrainsMono Nerd Font:h13"

-- Neovide GUI settings. These globals are read when the GUI attaches, so set
-- them here rather than in a lazy-loaded plugin. Animations are enabled with
-- Neovide's normal timings; blur/shadow stay off to keep Android GPU cost low.
vim.g.neovide_cursor_animation_length = 0.15
vim.g.neovide_cursor_trail_size = 1.0
vim.g.neovide_scroll_animation_length = 0.3
vim.g.neovide_position_animation_length = 0.15
vim.g.neovide_floating_blur = false
vim.g.neovide_floating_shadow = false
vim.g.neovide_normal_opacity = 1.0
vim.g.neovide_opacity = 1.0
vim.g.neovide_confirm_quit = false
vim.g.neovide_refresh_rate = 60
vim.g.neovide_refresh_rate_idle = 5
vim.g.neovide_padding_top = 0
vim.g.neovide_padding_bottom = 0
vim.g.neovide_padding_left = 0
vim.g.neovide_padding_right = 0

-- Keep LazyVim's GUI pickers/explorer on the bundled Snacks backend.
vim.g.lazyvim_picker = "snacks"
vim.g.lazyvim_check_order = false

-- Make pip/npm user executables visible to Neovim and every LSP/formatter it spawns.
local user_bin = vim.fn.expand("~/.local/bin")
if vim.env.PATH and not vim.env.PATH:find(user_bin, 1, true) then
  vim.env.PATH = user_bin .. ":" .. vim.env.PATH
end

-- Let the cursor sit one cell past the last character of a line.
-- Keeps LazyVim's "block" value so visual-block editing still works.
vim.opt.virtualedit:append("onemore")
vim.opt.cursorline = false
vim.api.nvim_create_autocmd("VimEnter", {
  callback = function()
    vim.opt.cursorline = false
  end,
})
