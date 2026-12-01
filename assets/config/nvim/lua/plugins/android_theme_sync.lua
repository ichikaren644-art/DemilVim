-- Keep the Android chrome (Skia keyboard, panels, status/navigation bars)
-- glued to the active Neovim colorscheme.
--
-- Neovide registers `vim.g.neovide_channel_id` on the attached UI channel, so
-- Lua can push the current highlight colors to the Rust overlay with a plain
-- rpcnotify. The Rust side caches them and recolors the whole GUI chrome.

local M = {}

local function channel()
  local id = vim.g.neovide_channel_id
  if id == nil or id == 0 then
    return nil
  end
  return id
end

local function color(group, attribute, fallback)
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

function M.notify()
  local id = channel()
  if not id then
    return
  end

  local bg = color("Normal", "bg", "#11151c")
  local fg = color("Normal", "fg", "#d9e3f2")
  local float = color("NormalFloat", "bg", color("Pmenu", "bg", bg))
  local dim = color("Comment", "fg", color("AndroidDim", "fg", "#72849c"))
  local accent = color("AndroidAccent", "fg", color("AndroidMint", "fg", "#a4e86b"))
  local accent_alt = color("AndroidSky", "fg", color("AndroidMint", "fg", "#72e6c3"))

  vim.rpcnotify(id, "neovide.android_theme", {
    name = vim.g.colors_name or "",
    background = bg,
    foreground = fg,
    float = float,
    dim = dim,
    accent = accent,
    accent_alt = accent_alt,
  })
end

_G.DemilVimThemeSync = M

vim.api.nvim_create_user_command("DemilVimThemeSync", function()
  M.notify()
end, { bar = true, force = true })

vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("DemilVimThemeSync", { clear = true }),
  pattern = "*",
  callback = function()
    -- Android rice reapplies its custom highlights shortly after ColorScheme.
    vim.defer_fn(M.notify, 12)
  end,
})

-- The UI channel is registered during startup, so retry until it exists.
for _, delay in ipairs({ 60, 250, 800, 1600 }) do
  vim.defer_fn(M.notify, delay)
end

return {}
