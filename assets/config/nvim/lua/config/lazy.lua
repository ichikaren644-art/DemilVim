local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
-- Android has no reliable git binary/network. Neovide bundles the entire
-- LazyVim plugin set as APK assets, so never try to clone anything here.
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  vim.notify("Bundled lazy.nvim is missing; reinstall the APK", vim.log.levels.ERROR)
  return
end
vim.opt.rtp:prepend(lazypath)

require("lazy").setup({
  git = { timeout = 600, filter = false },
  spec = {
    -- add LazyVim and import its plugins
    { "LazyVim/LazyVim", import = "lazyvim.plugins" },
    -- import/override with your plugins
    { import = "plugins" },
  },
  defaults = {
    -- By default, only LazyVim plugins will be lazy-loaded. Your custom plugins will load during startup.
    -- If you know what you're doing, you can set this to `true` to have all your custom plugins lazy-loaded by default.
    lazy = false,
    -- It's recommended to leave version=false for now, since a lot the plugin that support versioning,
    -- have outdated releases, which may break your Neovim install.
    version = false, -- always use the latest git commit
    -- version = "*", -- try installing the latest stable version for plugins that support semver
  },
  -- Everything is already installed from the APK. Disable lazy.nvim's
  -- auto-install so missing files produce an error instead of spawning git.
  install = { missing = false, colorscheme = { "tokyonight", "habamax" } },
  checker = {
    enabled = false, -- no network/plugin updates on Android
    notify = false,
  },
  -- Do not hot-reload plugins when a Lua file is edited. A half-written config
  -- must never tear down the running Termux server or the Android UI; changes
  -- apply on the next deliberate restart.
  change_detection = { enabled = false, notify = false },
  performance = {
    rtp = {
      -- disable some rtp plugins
      disabled_plugins = {
        "gzip",
        -- "matchit",
        -- "matchparen",
        -- "netrwPlugin",
        "tarPlugin",
        "tohtml",
        "tutor",
        "zipPlugin",
      },
    },
  },
})
