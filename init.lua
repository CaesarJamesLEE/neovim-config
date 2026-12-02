--set \ as global leader for global key bindings
--set <Space> as local leader for buffer specific key bindings
vim.g.mapleader = "\\"
vim.g.maplocalleader = " "

--setup the host before plugins start external processes
require("modules.os").setup()

require("config.options")
require("config.lazy")
