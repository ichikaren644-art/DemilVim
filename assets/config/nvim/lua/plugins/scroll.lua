-- Instant scrolling: no animation timers, no smear, no lag.
-- Animated scrolling (even at 144 fps) hammers Termux's redraw loop.
return {
  "folke/snacks.nvim",
  opts = {
    scroll = { enabled = false },
  },
}
