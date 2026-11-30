local lines = {}
local function snap(tag)
  local wins = {}
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    local ok, cfg = pcall(vim.api.nvim_win_get_config, w)
    if ok and cfg.relative ~= "" then
      table.insert(wins, {
        win = w,
        relative = cfg.relative,
        row = cfg.row,
        col = cfg.col,
        width = cfg.width,
        height = cfg.height,
        title = cfg.title,
        ft = vim.bo[vim.api.nvim_win_get_buf(w)].filetype,
      })
    end
  end
  table.insert(lines, tag .. "=" .. vim.fn.json_encode({
    mode = vim.api.nvim_get_mode().mode,
    cmdtype = vim.fn.getcmdtype(),
    cmdline = vim.fn.getcmdline(),
    floats = wins,
  }))
end
snap("before")
vim.api.nvim_feedkeys(":", "n", false)
vim.defer_fn(function()
  snap("after")
  local f = io.open("/sdcard/Download/noice-probe.txt", "w")
  f:write(table.concat(lines, "\n"))
  f:close()
end, 250)
return "ok"
