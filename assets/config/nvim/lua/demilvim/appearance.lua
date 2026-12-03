-- DemilVim appearance persistence.
--
-- The Android settings panel writes a small JSON state into Neovim's data dir.
-- Keep this module add-only: a user may edit other config files freely, but
-- this generated state is owned by DemilVim and safe to overwrite on exit.

local M = {}

local VERSION = 1
local STATE_PATH = vim.fn.stdpath("data") .. "/demilvim/appearance.json"
local DEFAULT_THEME = "catppuccin-mocha"

local THEMES = {
  vague = "vague",
  tokyonight = "tokyonight",
  ["tokyonight-storm"] = "tokyonight-storm",
  ["tokyonight-day"] = "tokyonight-day",
  ["catppuccin-mocha"] = "catppuccin-mocha",
  -- Older builds stored the unqualified name; keep it readable.
  catppuccin = "catppuccin-mocha",
  habamax = "habamax",
  desert = "desert",
  slate = "slate",
}

local CURSORS = {
  auto = "set guicursor&",
  block = "set guicursor=n-v-c:block-Cursor,i-ci-ve:block-Cursor,r-cr-o:block-Cursor,t:block-Cursor",
  bar = "set guicursor=n-v-c:ver20-Cursor,i-ci-ve:ver20-Cursor,r-cr-o:ver20-Cursor,t:ver20-Cursor",
  underline = "set guicursor=n-v-c:hor20-Cursor,i-ci-ve:hor20-Cursor,r-cr-o:hor20-Cursor,t:hor20-Cursor",
}

local VFX = {
  off = "",
  ripple = "ripple",
  sonicboom = "sonicboom",
  wireframe = "wireframe",
  railgun = "railgun",
  torpedo = "torpedo",
  pixiedust = "pixiedust",
  ripple_sonic = { "ripple", "sonicboom" },
}

local MOTION = {
  snappy = { animation = 0.06, trail = 0.5 },
  smooth = { animation = 0.15, trail = 1.0 },
  silky = { animation = 0.30, trail = 1.6 },
}

local SCREEN_SCALE = {
  compact = 0.85,
  normal = 1.0,
  full = 1.25,
}

local function normalize(raw)
  if type(raw) ~= "table" then
    return nil
  end
  local state = {}
  if THEMES[raw.theme] then
    state.theme = THEMES[raw.theme]
  end
  if CURSORS[raw.cursor] then
    state.cursor = raw.cursor
  end
  if VFX[raw.vfx] ~= nil then
    state.vfx = raw.vfx
  end
  if MOTION[raw.motion] then
    state.motion = raw.motion
  end
  if SCREEN_SCALE[raw.screen_scale] then
    state.screen_scale = raw.screen_scale
  end
  if vim.tbl_isempty(state) then
    return nil
  end
  return state
end

function M.load()
  if vim.fn.filereadable(STATE_PATH) ~= 1 then
    return nil
  end
  local ok, decoded = pcall(
    vim.fn.json_decode,
    table.concat(vim.fn.readfile(STATE_PATH), "\n")
  )
  if not ok or type(decoded) ~= "table" or decoded.v ~= VERSION then
    return nil
  end
  return normalize(decoded)
end

function M.save(raw)
  local state = normalize(raw) or {}
  local payload = {
    v = VERSION,
    theme = state.theme or DEFAULT_THEME,
    cursor = state.cursor or "auto",
    vfx = state.vfx or "off",
    motion = state.motion or "smooth",
    screen_scale = state.screen_scale or "normal",
  }
  vim.fn.mkdir(vim.fn.fnamemodify(STATE_PATH, ":h"), "p")
  local handle = assert(io.open(STATE_PATH, "w"))
  handle:write(vim.fn.json_encode(payload))
  handle:close()
  return payload
end

function M.theme(state)
  return state and THEMES[state.theme] or DEFAULT_THEME
end

-- Markers let an exit save preserve settings that were applied on a previous
-- launch, even if the Android panel's own indices were reset in the meantime.
function M.current()
  local state = M.load() or {}
  if vim.g.colors_name then
    state.theme = THEMES[vim.g.colors_name] or state.theme or DEFAULT_THEME
  end
  state.cursor = vim.g.demilvim_appearance_cursor or state.cursor or "auto"
  state.vfx = vim.g.demilvim_appearance_vfx or state.vfx or "off"
  state.motion = vim.g.demilvim_appearance_motion or state.motion or "smooth"
  state.screen_scale = vim.g.demilvim_appearance_screen_scale or state.screen_scale or "normal"
  return state
end

function M.save_current()
  return M.save(M.current())
end

function M.set_theme(id)
  if THEMES[id] then
    pcall(vim.cmd.colorscheme, THEMES[id])
  end
end

function M.set_cursor(id)
  if CURSORS[id] then
    pcall(vim.cmd, CURSORS[id])
    vim.g.demilvim_appearance_cursor = id
  end
end

function M.set_vfx(id)
  if VFX[id] ~= nil then
    vim.g.neovide_cursor_vfx_mode = VFX[id]
    vim.g.demilvim_appearance_vfx = id
  end
end

function M.set_motion(id)
  local motion = MOTION[id]
  if motion then
    vim.g.neovide_cursor_animation_length = motion.animation
    vim.g.neovide_cursor_trail_size = motion.trail
    vim.g.demilvim_appearance_motion = id
  end
end

function M.set_screen_scale(id)
  local scale = SCREEN_SCALE[id]
  if scale then
    vim.g.neovide_scale_factor = scale
    vim.g.demilvim_appearance_screen_scale = id
  end
end

function M.apply_runtime(state)
  if not state then
    return
  end
  if state.cursor and CURSORS[state.cursor] then
    M.set_cursor(state.cursor)
  end
  if state.vfx and VFX[state.vfx] ~= nil then
    M.set_vfx(state.vfx)
  end
  if state.motion and MOTION[state.motion] then
    M.set_motion(state.motion)
  end
  if state.screen_scale and SCREEN_SCALE[state.screen_scale] then
    M.set_screen_scale(state.screen_scale)
  end
end

function M.apply(state)
  if not state then
    return
  end
  if state.theme then
    M.set_theme(state.theme)
  end
  M.apply_runtime(state)
end

return M