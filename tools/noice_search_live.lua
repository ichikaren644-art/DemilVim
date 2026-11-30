-- Live patch: give / and ? a distinct SEARCH popup without restarting Neovim.
local C = require("noice.config")
local base = C.options.views.cmdline_popup
local search = vim.tbl_deep_extend("force", {}, base)
search.size = { width = "auto", min_width = 32, max_width = 72, height = "auto" }
search.zindex = 301
C.options.views.cmdline_popup_search = search

for _, name in ipairs({ "search_down", "search_up" }) do
  local format = C.options.cmdline.format[name]
  if format then
    format.view = "cmdline_popup_search"
    format.title = " SEARCH "
    format.opts = format.opts or {}
    format.opts.border = format.opts.border or {}
    format.opts.border.text = format.opts.border.text or {}
    format.opts.border.text.top = " SEARCH "
  end
end

for _, route in ipairs(C.options.routes) do
  local kind = route.filter and route.filter.kind
  if kind == "search_down" or kind == "search_up" then
    route.view = "cmdline_popup_search"
    route.opts = route.opts or {}
    route.opts.border = route.opts.border or {}
    route.opts.border.text = route.opts.border.text or {}
    route.opts.border.text.top = " SEARCH "
  end
end
return "ok"
