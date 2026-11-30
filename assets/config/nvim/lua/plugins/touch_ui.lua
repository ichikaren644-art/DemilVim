-- Touch-first discoverability: register the bundled Snacks backend and make
-- which-key look like a simple game menu instead of a developer cheat sheet.
return {
  -- The offline bundle already ships Snacks; these extras register its picker,
  -- keymap browser and file explorer with LazyVim's <leader> mappings.
  { import = "lazyvim.plugins.extras.editor.snacks_picker" },
  { import = "lazyvim.plugins.extras.editor.snacks_explorer" },

  {
    "folke/which-key.nvim",
    opts = function(_, opts)
      opts.preset = "modern"
      opts.delay = 90
      opts.expand = 0

      opts.win = vim.tbl_deep_extend("force", opts.win or {}, {
        border = "rounded",
        padding = { 1, 2 },
        title = true,
        title_pos = "center",
        wo = { winblend = 0 },
      })
      opts.layout = vim.tbl_deep_extend("force", opts.layout or {}, {
        width = { min = 34 },
        spacing = 4,
      })
      opts.sort = { "local", "group", "alphanum", "mod" }
      opts.icons = vim.tbl_deep_extend("force", opts.icons or {}, {
        separator = " ▸ ",
        group = "▸",
        -- Keep the menu clean: only the curated category icons below appear.
        mappings = true,
        rules = {},
        colors = true,
      })
      opts.plugins = vim.tbl_deep_extend("force", opts.plugins or {}, {
        presets = { windows = false },
      })

      local labels = {
        ["<leader>a"] = { group = "Agent / OpenCode", icon = { icon = " ", color = "green" } },
        ["<leader>b"] = { group = "Buffers", icon = { icon = "󰈔 ", color = "cyan" } },
        ["<leader>c"] = { group = "Code / LSP", icon = { icon = " ", color = "orange" } },
        ["<leader>f"] = { group = "Find / Files", icon = { icon = " ", color = "green" } },
        ["<leader>g"] = { group = "Git", icon = { icon = " ", color = "red" } },
        ["<leader>l"] = { group = "Demil / Plugins", icon = { icon = "󰒲 ", color = "purple" } },
        ["<leader>q"] = { group = "Quit", icon = { icon = "󰈆 ", color = "red" } },
        ["<leader>r"] = { group = "Run / Build", icon = { icon = "󰃤 ", color = "yellow" } },
        ["<leader>s"] = { group = "Search", icon = { icon = " ", color = "green" } },
        ["<leader>t"] = { group = "Terminal", icon = { icon = " ", color = "red" } },
        ["<leader>u"] = { group = "UI / Toggles", icon = { icon = "󰙵 ", color = "cyan" } },
        ["<leader>w"] = { group = "Windows / Splits", icon = { icon = " ", color = "blue" } },
        ["<leader>x"] = { group = "Diagnostics / Lists", icon = { icon = "󱖫 ", color = "green" } },
      }
      local found = {}

      local function apply(spec)
        for _, item in ipairs(spec or {}) do
          if type(item) == "table" then
            local key = item[1]
            if type(key) == "string" and labels[key] then
              item.group = labels[key].group
              item.icon = labels[key].icon
              found[key] = true
            end
            apply(item)
          end
        end
      end

      opts.spec = opts.spec or {}
      apply(opts.spec)

      local extra = { mode = { "n", "x" } }
      for key, label in pairs(labels) do
        if not found[key] then
          table.insert(extra, { key, group = label.group, icon = label.icon })
        end
      end
      if #extra > 0 then
        table.insert(opts.spec, extra)
      end
    end,
  },
}
