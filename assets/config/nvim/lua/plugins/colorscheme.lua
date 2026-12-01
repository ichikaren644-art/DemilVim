local appearance = require("demilvim.appearance")
local ok, saved = pcall(appearance.load)
saved = ok and saved or nil

return {
  {
    "vague-theme/vague.nvim",
    lazy = false,
    priority = 1000,
    opts = { transparent = false, bold = true, italic = true },
  },
  {
    "LazyVim/LazyVim",
    opts = function(_, opts)
      opts.colorscheme = appearance.theme(saved) or "catppuccin-mocha"
      return opts
    end,
  },
  {
    "LazyVim/LazyVim",
    init = function()
      -- re-apply runtime tweaks AFTER every colorscheme load
      vim.api.nvim_create_autocmd("ColorScheme", {
        callback = function()
          pcall(appearance.apply_runtime, saved)
        end,
      })
    end,
  },
}
