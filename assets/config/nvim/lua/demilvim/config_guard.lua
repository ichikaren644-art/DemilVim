-- Safe Lua config editing for DemilVim.
--
-- Editing a config file must never hot-reload plugins or tear down the Termux
-- server. lazy.nvim change detection is disabled in config/lazy.lua; this module
-- only validates syntax and reports problems clearly.

local M = {}

local function config_root()
  return vim.fn.stdpath("config")
end

local function is_config_file(file)
  local root = config_root()
  return type(file) == "string" and string.find(file, root, 1, true) == 1
end

local function lua_files()
  local root = config_root()
  local files = vim.fn.glob(root .. "/lua/**/*.lua", true, true)
  if type(files) ~= "table" then
    files = { files }
  end
  table.insert(files, root .. "/init.lua")
  return files
end

function M.check()
  local errors = {}
  for _, file in ipairs(lua_files()) do
    local chunk, err = loadfile(file)
    if not chunk then
      table.insert(errors, file .. ": " .. tostring(err))
    end
  end

  if #errors > 0 then
    vim.notify("DemilVim config errors:\n" .. table.concat(errors, "\n"), vim.log.levels.ERROR)
    return false
  end

  vim.notify("DemilVim config OK", vim.log.levels.INFO)
  return true
end

vim.api.nvim_create_user_command("DemilConfigCheck", function()
  M.check()
end, { bar = true, force = true })

vim.api.nvim_create_autocmd("BufWritePost", {
  group = vim.api.nvim_create_augroup("DemilVimConfigGuard", { clear = true }),
  pattern = { "*/lua/**/*.lua", "*/init.lua" },
  callback = function(event)
    if not is_config_file(event.file) then
      return
    end
    local chunk, err = loadfile(event.file)
    if not chunk then
      vim.notify(
        "DemilVim config not applied: " .. event.file .. "\n" .. tostring(err),
        vim.log.levels.ERROR
      )
    end
  end,
})

return M
