-- DemilVim branding on top of the installed LazyVim distribution.
-- The plugin directory stays `LazyVim/LazyVim` so the offline bundle keeps
-- working; only the user-facing name and commands are renamed.

vim.cmd([[
  command! -nargs=* -bang -bar DemilVim Lazy<bang> <args>
  command! -nargs=0 -bar DemilVimExtras LazyExtras
  command! -nargs=0 -bar DemilVimHealth LazyHealth
]])

-- Lazy alias that works even before LazyVim finishes loading.
_G.DemilVim = setmetatable({}, {
  __index = function(_, key)
    local lazyvim = rawget(_G, "LazyVim")
    return lazyvim and lazyvim[key] or nil
  end,
})

return {
  {
    "snacks.nvim",
    opts = function(_, opts)
      opts.dashboard = opts.dashboard or {}
      local preset = opts.dashboard.preset or {}

      local default_header = [[
   ██████╗ ███████╗███╗   ███╗██╗     ██╗██╗   ██╗██╗███╗   ███╗
   ██╔══██╗██╔════╝████╗ ████║██║     ██║██║   ██║██║████╗ ████║
   ██║  ██║█████╗  ██╔████╔██║██║     ██║██║   ██║██║██╔████╔██║
   ██║  ██║██╔══╝  ██║╚██╔╝██║██║     ██║██║   ██║██║██║╚██╔╝██║
   ██████╔╝███████╗██║ ╚═╝ ██║███████╗██║╚██████╔╝██║██║ ╚═╝ ██║
   ╚═════╝ ╚══════╝╚═╝     ╚═╝╚══════╝╚═╝ ╚═════╝ ╚═╝╚═╝     ╚═╝
      ]]

      -- Set `vim.g.demilvim_header` in init.lua to use any text you want.
      -- Invalid values fall back to the bundled art instead of breaking startup.
      local header = vim.g.demilvim_header
      if type(header) ~= "string" or header == "" then
        header = default_header
      end
      local ok, err = pcall(function()
        preset.header = header
      end)
      if not ok then
        vim.notify("DemilVim header not applied: " .. tostring(err), vim.log.levels.WARN)
        preset.header = default_header
      end

      for _, item in ipairs(preset.keys or {}) do
        if item.desc == "Lazy Extras" then
          item.desc = "Demil Extras"
        elseif item.desc == "Lazy" then
          item.desc = "Demil"
        end
      end

      opts.dashboard.preset = preset
    end,
  },
}
