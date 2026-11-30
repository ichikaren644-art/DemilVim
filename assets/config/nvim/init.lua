-- bootstrap lazy.nvim, DemilVim (LazyVim-based) and your plugins
require("config.lazy")

-- Load touch quit protection immediately. Waiting for VeryLazy leaves a short
-- window where a typed :q can stop the Termux server before Neovide detaches.
require("config.keymaps")

-- Validate Lua edits without auto-reloading plugins; use :DemilConfigCheck.
require("demilvim.config_guard")
