-- Full-stack (TypeScript/React + Python/FastAPI) setup tuned for Termux.
--
-- Mason is intentionally neutered: its prebuilt binaries are glibc-linked and
-- do not run on Android/bionic. Every LSP/Formatter below is installed through
-- npm or pip and is expected on $PATH.

local function add_to_path(dir)
  if dir == "" or vim.fn.isdirectory(dir) ~= 1 then
    return
  end
  if not (vim.env.PATH or ""):find(dir, 1, true) then
    vim.env.PATH = dir .. ":" .. (vim.env.PATH or "")
  end
end

local function sync_local_bins()
  local cwd = vim.fn.getcwd()
  add_to_path(cwd .. "/node_modules/.bin")
  add_to_path(cwd .. "/.venv/bin")

  local db = cwd .. "/backend/app.db"
  if vim.fn.filereadable(db) == 1 then
    vim.g.dbs = { dev = "sqlite:" .. db }
  end
end

vim.api.nvim_create_autocmd({ "VimEnter", "DirChanged" }, {
  group = vim.api.nvim_create_augroup("fullstack_path", { clear = true }),
  callback = sync_local_bins,
})

-- Belt-and-braces: make sure pyright attaches even when mason-lspconfig's
-- automatic_enable logic runs before our npm-installed server is registered.
vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("fullstack_pyright", { clear = true }),
  pattern = "python",
  callback = function(args)
    vim.defer_fn(function()
      if not vim.api.nvim_buf_is_valid(args.buf) then
        return
      end
      if #vim.lsp.get_clients({ bufnr = args.buf, name = "pyright" }) > 0 then
        return
      end
      local cfg = vim.lsp.config.pyright
      if cfg then
        -- Resolve root_dir ourselves: vim.lsp.start() does not invoke the
        -- function form, which otherwise leaves pyright using the bogus
        -- "/<default workspace root>" path and throws a red error on startup.
        local root = cfg.root_dir
        cfg = vim.tbl_deep_extend("force", {}, cfg)
        if type(root) == "function" then
          cfg.root_dir = root(vim.api.nvim_buf_get_name(args.buf))
        end
        vim.lsp.start(cfg, { bufnr = args.buf })
      end
    end, 300)
  end,
})

return {
  ------------------------------------------------------------------ mason
  {
    "mason-org/mason.nvim",
    opts = function(_, opts)
      opts.ensure_installed = {}
    end,
  },
  {
    "mason-org/mason-lspconfig.nvim",
    opts = function(_, opts)
      opts.ensure_installed = {}
    end,
  },
  {
    "jay-babu/mason-nvim-dap.nvim",
    optional = true,
    opts = function(_, opts)
      opts.ensure_installed = {}
      opts.automatic_installation = false
    end,
  },

  ------------------------------------------------------------------- lsp
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        -- Mason's binaries are glibc-only and fail with "current platform is
        -- unsupported" on Termux. Everything below is installed via npm/pkg
        -- or disabled instead.
        lua_ls = { enabled = false, mason = false }, -- no Termux-compatible build
        ruff = { enabled = false },
        ruff_lsp = { enabled = false },
        ts_ls = {
          mason = false,
          cmd = { "typescript-language-server", "--stdio" },
          filetypes = { "javascript", "javascriptreact", "typescript", "typescriptreact" },
          settings = {
            typescript = {
              inlayHints = {
                includeInlayParameterNameHints = "literal",
                includeInlayFunctionParameterTypeHints = true,
                includeInlayVariableTypeHints = true,
                includeInlayPropertyDeclarationTypeHints = true,
              },
            },
            javascript = {
              inlayHints = {
                includeInlayParameterNameHints = "literal",
                includeInlayFunctionParameterTypeHints = true,
                includeInlayVariableTypeHints = true,
              },
            },
          },
        },
        html = {
          mason = false,
          cmd = { "vscode-html-language-server", "--stdio" },
          init_options = { provideFormatter = false }, -- prettier formats instead
        },
        cssls = {
          mason = false,
          cmd = { "vscode-css-language-server", "--stdio" },
          init_options = { provideFormatter = false },
        },
        jsonls = {
          mason = false,
          cmd = { "vscode-json-language-server", "--stdio" },
          init_options = { provideFormatter = false },
        },
        pyright = {
          mason = false,
          cmd = { "pyright-langserver", "--stdio" },
          root_dir = function(fname)
            return vim.fs.root(fname, {
              "pyproject.toml",
              "requirements.txt",
              ".git",
              "package.json",
            }) or vim.fn.getcwd()
          end,
          settings = {
            python = {
              analysis = {
                typeCheckingMode = "basic",
                autoSearchPaths = true,
                useLibraryCodeForTypes = true,
                diagnosticMode = "openFilesOnly",
              },
            },
          },
        },
        sqlls = {
          mason = false,
          cmd = { "sql-language-server", "up", "--method", "stdio" },
          filetypes = { "sql", "mysql" },
        },
        -- Keep C++ available (you already compile it with <leader>rr).
        clangd = { mason = false, enabled = vim.fn.executable("clangd") == 1 },
      },
    },
  },

  -------------------------------------------------------------- formatting
  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        javascript = { "prettier" },
        javascriptreact = { "prettier" },
        typescript = { "prettier" },
        typescriptreact = { "prettier" },
        css = { "prettier" },
        scss = { "prettier" },
        html = { "prettier" },
        json = { "prettier" },
        jsonc = { "prettier" },
        yaml = { "prettier" },
        markdown = { "prettier" },
        python = { "isort", "black" },
      },
    },
  },

  ----------------------------------------------------------------- linting
  {
    "mfussenegger/nvim-lint",
    opts = {
      linters_by_ft = {
        javascript = { "eslint" },
        javascriptreact = { "eslint" },
        typescript = { "eslint" },
        typescriptreact = { "eslint" },
      },
    },
  },

  -------------------------------------------------------------- treesitter
  {
    "nvim-treesitter/nvim-treesitter",
    opts = function(_, opts)
      opts.ensure_installed = vim.list_extend(opts.ensure_installed or {}, {
        "javascript",
        "typescript",
        "tsx",
        "jsdoc",
        "json",
        "html",
        "css",
        "python",
        "sql",
        "bash",
        "markdown",
        "markdown_inline",
        "yaml",
        "toml",
      })
    end,
  },

  --------------------------------------------------------------------- dap
  {
    "nvim-dap-python",
    optional = true,
    config = function()
      require("dap-python").setup(vim.fn.expand("~/.local/bin/debugpy-adapter"))
    end,
  },
  {
    "mfussenegger/nvim-dap",
    optional = true,
    init = function()
      LazyVim.on_very_lazy(function()
        local ok, dap = pcall(require, "dap")
        if not ok then
          return
        end
        dap.configurations.python = vim.list_extend(dap.configurations.python or {}, {
          {
            type = "python",
            request = "launch",
            name = "FastAPI (uvicorn)",
            module = "uvicorn",
            args = { "backend.main:app", "--reload", "--host", "0.0.0.0", "--port", "8000" },
            console = "integratedTerminal",
            justMyCode = false,
          },
          {
            type = "python",
            request = "launch",
            name = "Python: current file",
            program = "${file}",
            console = "integratedTerminal",
          },
          {
            type = "python",
            request = "launch",
            name = "Pytest: current file",
            module = "pytest",
            args = { "${file}", "-q" },
            console = "integratedTerminal",
            justMyCode = false,
          },
        })
      end)
    end,
  },

  ----------------------------------------------------------------- database
  {
    "tpope/vim-dadbod",
    lazy = true,
    cmd = { "DB" },
  },
  {
    "kristijanhusak/vim-dadbod-ui",
    dependencies = { "tpope/vim-dadbod" },
    cmd = { "DBUI", "DBUIToggle", "DBUIFindBuffer", "DBUIRenameBuffer" },
    keys = {
      { "<leader>Db", "<cmd>DBUIToggle<cr>", desc = "DB UI" },
      { "<leader>Df", "<cmd>DBUIFindBuffer<cr>", desc = "DB Find Buffer" },
    },
    init = function()
      vim.g.db_ui_use_nerd_fonts = 1
      vim.g.db_ui_save_location = vim.fn.stdpath("data") .. "/db_ui"
      vim.g.db_ui_show_database_icon = 1
    end,
  },
  {
    "kristijanhusak/vim-dadbod-completion",
    lazy = true,
    ft = { "sql", "mysql" },
  },
}
