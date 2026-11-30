return {
  {
    "neovim/nvim-lspconfig",
    -- NOTE: don't override `config` here — LazyVim's own config handles
    -- diagnostics, keymaps, inlay hints and vim.lsp.enable() for every server.
    opts = {
      servers = {
        -- use the system clangd (already installed in Termux)
        clangd = { mason = false },
      },
    },
  },
  {
    "nvim-treesitter/nvim-treesitter",
    opts = function(_, opts)
      opts.ensure_installed = opts.ensure_installed or {}
      vim.list_extend(opts.ensure_installed, { "c", "cpp" })
    end,
  },
}
