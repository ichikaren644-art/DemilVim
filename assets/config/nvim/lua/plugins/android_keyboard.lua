-- Neovide on Android: explicit soft keyboard control.
-- The KEY/HIDE buttons control the keyboard; this adds a repeatable toggle.
local function neovide_channel()
  return vim.g.neovide_channel_id
end

local function set_keyboard(visible)
  local channel = neovide_channel()
  if not channel then
    return
  end
  vim.rpcnotify(channel, "neovide.android_keyboard", visible)
  vim.g.neovide_android_keyboard_visible = visible
end

vim.api.nvim_create_user_command("NeovideKeyboard", function(opts)
  local arg = (opts.args or ""):lower()
  if arg == "show" then
    set_keyboard(true)
  elseif arg == "hide" then
    set_keyboard(false)
  else
    set_keyboard(not vim.g.neovide_android_keyboard_visible)
  end
end, { nargs = "?" })

if neovide_channel() then
  vim.keymap.set({ "n", "v", "i", "c" }, "<leader>K", function()
    vim.cmd("NeovideKeyboard")
  end, { desc = "Toggle Android soft keyboard" })
end

return {}
