local opt = vim.opt

--=== spell ===
opt.spell = true
opt.spelllang = { "en_us" }
opt.spellfile = vim.fn.stdpath("config") .. "/spell/en.utf-8.add"

--=== files ===
opt.undofile = true --store undo history in a file
opt.confirm = true --confirm before abandoning changes

--=== clipboard ===
opt.clipboard = "" --keep deletes and changes out of the system clipboard

--=== UI ===
opt.number = true --show line numbers
opt.relativenumber = true --show relative line numbers
opt.signcolumn = "yes" --always show sign column
opt.termguicolors = true --enable true colors
opt.winborder = "rounded" --use rounded floating windows
opt.cursorline = true --highlight current line
opt.cursorcolumn = true --highlight current column
opt.colorcolumn = "80,120" --highlight column 80 and 120

--=== search ===
opt.ignorecase = true --ignore case when searching
opt.smartcase = true --case-sensitive if uppercase is used

--=== indentation ===
opt.tabstop = 4 --display tabs as 4 spaces
opt.shiftwidth = 4 --indent by 4 spaces
opt.softtabstop = 4 --insert/delete 4 spaces with tab
opt.expandtab = true --use spaces instead of tabs
opt.smartindent = true --smart auto-indentation
opt.shiftround = true --round indentation to `shiftwidth`

--=== lines ===
opt.wrap = true --wrap long lines
opt.linebreak = true --wrap at word boundaries
opt.breakindent = true --preserve indentation when wrapping
opt.scrolloff = 3 --keep 3 lines around the cursor

--=== format ===
--j: remove comment leader when joining lines (`J`)
--r: continue comment after `<CR>` in insert mode
--l: don't break an already-long line
--n: recognize numbered lists
opt.formatoptions = "jrln" --configure automatic formatting

--=== completion ===
opt.completeopt = {
    "menu",
    "menuone",
    "noselect",
}

--=== windows ===
opt.splitbelow = true --open horizontal splits below
opt.splitright = true --open vertical splits to the right
opt.foldlevel = 99 --start with folds open

--=== timing ===
opt.updatetime = 250 --update interval in milliseconds
opt.timeoutlen = 500 --mapping timeout in milliseconds
