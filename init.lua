--set \ as global leader for global key bindings
--set <Space> as local leader for buffer specific key bindings
vim.g.mapleader = "\\"
vim.g.maplocalleader = " "

require("config.options")
require("config.lazy")
