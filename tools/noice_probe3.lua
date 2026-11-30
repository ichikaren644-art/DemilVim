vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "n", false)
vim.api.nvim_feedkeys(":", "n", false)
vim.defer_fn(function()
  local out = {}
  local U = require("noice.ui")
  out[#out + 1] = "cmd_handler=" .. tostring(U._handlers.cmdline ~= false)
  out[#out + 1] = "active=" .. tostring(require("noice.ui.cmdline").active ~= nil)
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    local cfg = vim.api.nvim_win_get_config(w)
    if cfg.relative ~= "" then
      out[#out + 1] = vim.fn.json_encode({
        win = w, relative = cfg.relative, row = cfg.row, col = cfg.col,
        width = cfg.width, height = cfg.height, title = cfg.title,
      })
    end
  end
  local f = io.open("/sdcard/Download/noice-probe3.txt", "w")
  f:write(table.concat(out, "\n"))
  f:close()
end, 300)
return "ok"
