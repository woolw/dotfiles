-- Options: editor behaviour, diagnostics display, yank highlight

vim.g.mapleader = " "
vim.g.maplocalleader = " "

local opt = vim.opt
opt.number = true
opt.relativenumber = true
opt.cursorline = true
opt.scrolloff = 8
opt.signcolumn = "yes"
opt.mouse = "a"

-- Soft wrap at word boundaries, keeping the indent
opt.wrap = true
opt.linebreak = true
opt.breakindent = true

opt.ignorecase = true
opt.smartcase = true
opt.inccommand = "split"

opt.splitright = true
opt.splitbelow = true
opt.laststatus = 3 -- one statusline for the whole window, not one per split
opt.showmode = false -- the statusline shows the mode
opt.winborder = "rounded" -- every floating window (hover, diagnostics, pickers)
opt.undofile = true
opt.updatetime = 250

opt.expandtab = true
opt.shiftwidth = 2
opt.tabstop = 2

-- Built-in LSP completion popup (see LspAttach below)
opt.completeopt = { "menuone", "noselect", "popup", "fuzzy" }

vim.diagnostic.config({
  virtual_text = true,
  severity_sort = true,
  float = { border = "rounded" },
})

vim.api.nvim_create_autocmd("TextYankPost", {
  desc = "Briefly highlight yanked text",
  callback = function()
    vim.hl.on_yank()
  end,
})

