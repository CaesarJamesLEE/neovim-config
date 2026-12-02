--use lazy.nvim plugin manager
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"

if not vim.uv.fs_stat(lazypath) then
    local lazyrepo = "https://github.com/folke/lazy.nvim.git"
    local result = require("modules.os").system({
        "git",
        "clone",
        "--filter=blob:none",
        "--branch=stable",
        lazyrepo,
        lazypath,
    })

end

--add lazy.nvim to neovim's runtime path
vim.opt.rtp:prepend(lazypath)

--setup lazy.nvim plugin manager
require("lazy").setup({
    --automatically check for plugin updates
    -- checker = { enabled = true },
})
