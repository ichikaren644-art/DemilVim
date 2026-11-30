-- Neovide initially attaches with ext_cmdline/ext_messages, then releases them
-- after startup. Noice computed its handlers during VeryLazy, before that
-- release, and disabled them permanently. Re-attach now that the UI options
-- are free so the cmdline popup can actually render.
local U = require("noice.ui")
U.disable()
U.enable()
return "ok"
