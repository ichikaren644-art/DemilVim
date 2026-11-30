-- Colorscheme selection. Catppuccin Mocha is the DemilVim default; a saved
-- Android settings-panel selection overrides it after exit/relaunch.
local appearance = require("demilvim.appearance")
local saved_appearance = appearance.load()

return {
  {
    "vague-theme/vague.nvim",
    lazy = false,
    priority = 1000,
    opts = {
      transparent = false,
      bold = true,
      italic = true,
    },
  },
  {
    "LazyVim/LazyVim",
    opts = function(_, opts)
      opts.colorscheme = appearance.theme(saved_appearance)
      appearance.apply_runtime(saved_appearance)
      return opts
    end,
  },
}
