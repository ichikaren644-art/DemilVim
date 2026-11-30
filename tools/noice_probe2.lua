local out = {}
vim.api.nvim_feedkeys(":", "n", false)
vim.defer_fn(function()
  local C = require("noice.ui.cmdline")
  out[#out + 1] = "active=" .. tostring(C.active ~= nil)
  out[#out + 1] = "message=" .. tostring(C.message ~= nil)
  out[#out + 1] = "mode=" .. vim.api.nvim_get_mode().mode
  out[#out + 1] = "cmdtype=" .. vim.fn.getcmdtype()
  local wins = {}
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    local cfg = vim.api.nvim_win_get_config(w)
    if cfg.relative ~= "" then
      table.insert(wins, w .. ":" .. cfg.relative .. ":" .. tostring(cfg.row) .. ":" .. tostring(cfg.width))
    end
  end
  out[#out + 1] = "floats=" .. table.concat(wins, ",")
  local f = io.open("/sdcard/Download/noice-probe2.txt", "w")
  f:write(table.concat(out, "\n"))
  f:close()
end, 300)
return "ok"
