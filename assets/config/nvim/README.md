# 💤 DemilVim

A personalized [LazyVim](https://github.com/LazyVim/LazyVim) setup for Termux and Neovide.
Refer to the [documentation](https://lazyvim.github.io/installation) to get started.

## Safe editing

Edit any Lua file freely. DemilVim never hot-reloads plugin specs while a file is
being written, so a half-finished edit cannot crash the Termux server or the
Android UI. Changes apply on the next deliberate restart.

- `:DemilConfigCheck` validates every Lua config file.
- To change the dashboard art without editing plugin code, set
  `vim.g.demilvim_header` in `init.lua` to any string.
