-- Neovim — plain Lua, symlinked to ~/.config/nvim by Home Manager.
-- Plugins, tree-sitter grammars, language servers and formatters all come
-- from Nix (home/shared/default.nix), so there is no plugin manager and no
-- mason here. Add a plugin there, rebuild, then configure it below.
-- Check the setup with :checkhealth.

-- [[ Options ]] ---------------------------------------------------------------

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

-- [[ Theme ]] -----------------------------------------------------------------

-- Srcery on pure black, same as the KDE colour scheme and WezTerm. The editor
-- itself then clears its background (see the ColorScheme autocmd) so
-- WezTerm's transparency shows through.
vim.g.srcery_background = "#000000"

-- Srcery colours for the highlights below (statusline, floats, pickers)
local c = {
  black = "#000000",
  hard_black = "#121212",
  dark = "#1c1b19",
  gray1 = "#262626",
  gray2 = "#303030",
  gray5 = "#4e4e4e",
  dim = "#918175",
  tan = "#baa67f",
  cream = "#fce8c3",
  orange = "#ff5f00",
  bright_orange = "#ff8700",
  yellow = "#fbb829",
  red = "#ef2f27",
  green = "#98bc37",
  blue = "#68a8e4",
  magenta = "#ff5c8f",
  cyan = "#2be4d0",
}

-- Re-applied whenever a colorscheme loads, so they survive :colorscheme
vim.api.nvim_create_autocmd("ColorScheme", {
  desc = "Srcery tweaks on true black",
  callback = function()
    local hl = function(name, val)
      vim.api.nvim_set_hl(0, name, val)
    end
    -- Editor: no background of its own, so WezTerm's see-through black
    -- shows behind the text (floats and the statusline stay solid)
    for _, group in ipairs({ "Normal", "NormalNC", "SignColumn", "EndOfBuffer", "FoldColumn" }) do
      hl(group, vim.tbl_extend("force", vim.api.nvim_get_hl(0, { name = group }), { bg = "NONE" }))
    end
    hl("CursorLine", { bg = c.dark })
    hl("CursorLineNr", { fg = c.yellow, bold = true })
    hl("LineNr", { fg = c.gray5 })
    hl("WinSeparator", { fg = c.gray2 })
    -- Floating windows: black with a grey rounded border and a yellow title
    hl("NormalFloat", { fg = c.cream, bg = c.black })
    hl("FloatBorder", { fg = c.gray5, bg = c.black })
    hl("FloatTitle", { fg = c.yellow, bg = c.black, bold = true })
    hl("Pmenu", { fg = c.cream, bg = c.hard_black })
    hl("PmenuSel", { fg = c.black, bg = c.yellow, bold = true })
    -- Statusline (mini.statusline): mode block coloured by mode
    hl("StatusLine", { fg = c.cream, bg = c.dark })
    hl("StatusLineNC", { fg = c.dim, bg = c.dark })
    hl("MiniStatuslineModeNormal", { fg = c.black, bg = c.yellow, bold = true })
    hl("MiniStatuslineModeInsert", { fg = c.black, bg = c.green, bold = true })
    hl("MiniStatuslineModeVisual", { fg = c.black, bg = c.magenta, bold = true })
    hl("MiniStatuslineModeReplace", { fg = c.black, bg = c.red, bold = true })
    hl("MiniStatuslineModeCommand", { fg = c.black, bg = c.blue, bold = true })
    hl("MiniStatuslineModeOther", { fg = c.black, bg = c.cyan, bold = true })
    hl("MiniStatuslineDevinfo", { fg = c.cream, bg = c.gray2 })
    hl("MiniStatuslineFilename", { fg = c.cream, bg = c.dark })
    hl("MiniStatuslineFileinfo", { fg = c.tan, bg = c.gray2 })
    hl("MiniStatuslineInactive", { fg = c.dim, bg = c.dark })
    -- snacks: pickers, indent guides, dashboard
    hl("SnacksPickerMatch", { fg = c.bright_orange, bold = true })
    hl("SnacksPickerDir", { fg = c.dim })
    hl("SnacksIndent", { fg = c.gray1 })
    hl("SnacksIndentScope", { fg = c.gray5 })
    hl("SnacksDashboardHeader", { fg = c.cream })
    hl("SnacksDashboardIcon", { fg = c.yellow })
    hl("SnacksDashboardKey", { fg = c.orange, bold = true })
    hl("SnacksDashboardDesc", { fg = c.cream })
    hl("SnacksDashboardFile", { fg = c.cream })
    hl("SnacksDashboardDir", { fg = c.dim })
    hl("SnacksDashboardFooter", { fg = c.dim, italic = true })
  end,
})
vim.cmd.colorscheme("srcery")

-- [[ Tree-sitter ]] -----------------------------------------------------------

-- Grammars are compiled by Nix (nvim-treesitter.withPlugins); this only turns
-- highlighting and indentation on for filetypes that have one.
vim.api.nvim_create_autocmd("FileType", {
  desc = "Start tree-sitter where a grammar exists",
  callback = function(args)
    if pcall(vim.treesitter.start, args.buf) then
      vim.bo[args.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end
  end,
})

-- [[ LSP ]] -------------------------------------------------------------------

-- Servers are enabled implicitly: every nvim-lspconfig definition whose
-- program is on PATH gets turned on, so a project's devShell (loaded by
-- direnv before nvim starts) decides which languages have a server. Nothing
-- here lists languages. Per-server settings still go through vim.lsp.config.

-- Configs whose cmd is a function (they prefer a project-local node_modules
-- copy) can't be checked automatically, so name the program they need.
local fn_cmd_programs = {
  ts_ls = "typescript-language-server",
  html = "vscode-html-language-server",
  cssls = "vscode-css-language-server",
  jsonls = "vscode-json-language-server",
  eslint = "vscode-eslint-language-server",
  yamlls = "yaml-language-server",
  tailwindcss = "tailwindcss-language-server",
  biome = "biome",
  svelte = "svelteserver",
  astro = "astro-ls",
}

-- Configs launched through a general-purpose program (perl, R, java, node,
-- nc, …) that can be installed without the server; enable these by hand.
local skip = {
  perlls = true,
  r_language_server = true,
  julials = true,
  vespa_ls = true,
  turtle_ls = true,
  gitlab_duo = true,
  tvm_ffi_navigator = true,
  racket_langserver = true,
  fsharp_language_server = true,
  msbuild_project_tools_server = true,
  prolog_ls = true,
  unison = true,
  wolfram_lsp = true,
  raku_navigator = true, -- its cmd is `nil`, which is the Nix server's binary
}

-- Servers that do the same job: only the first one found is enabled.
local pick_one = {
  { "nil_ls", "nixd" },
  { "vtsls", "ts_ls", "tsgo" },
  { "lua_ls", "emmylua_ls" },
  { "clangd", "ccls" },
}

local function program_of(name)
  if fn_cmd_programs[name] then
    return fn_cmd_programs[name]
  end
  local ok, cfg = pcall(function()
    return vim.lsp.config[name]
  end)
  local cmd = ok and cfg and cfg.cmd
  return type(cmd) == "table" and type(cmd[1]) == "string" and cmd[1] or nil
end

local function enable_available_servers()
  local loser = {}
  for _, group in ipairs(pick_one) do
    local found = false
    for _, name in ipairs(group) do
      local prog = program_of(name)
      if found then
        loser[name] = true
      elseif prog and vim.fn.executable(prog) == 1 then
        found = true
      end
    end
  end

  local names = {}
  for _, file in ipairs(vim.api.nvim_get_runtime_file("lsp/*.lua", true)) do
    local name = vim.fn.fnamemodify(file, ":t:r")
    if not skip[name] and not loser[name] and not vim.tbl_contains(names, name) then
      local prog = program_of(name)
      if prog and vim.fn.executable(prog) == 1 then
        table.insert(names, name)
      end
    end
  end
  vim.lsp.enable(names)
end

-- Scanning ~430 definitions takes a few tens of ms, so do it right after
-- startup instead of during it; vim.lsp.enable then attaches to the buffers
-- that are already open.
vim.api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = function()
    vim.schedule(enable_available_servers)
  end,
})

vim.lsp.config("lua_ls", {
  -- Teach lua_ls about the Neovim runtime unless a project has its own .luarc
  on_init = function(client)
    local root = client.workspace_folders and client.workspace_folders[1].name
    if root and (vim.uv.fs_stat(root .. "/.luarc.json") or vim.uv.fs_stat(root .. "/.luarc.jsonc")) then
      return
    end
    client.config.settings.Lua = vim.tbl_deep_extend("force", client.config.settings.Lua or {}, {
      runtime = { version = "LuaJIT" },
      workspace = { checkThirdParty = false, library = { vim.env.VIMRUNTIME } },
    })
  end,
  settings = { Lua = {} },
})

-- nil (Nix) needs a flake's inputs locally for completion; fetch the ones
-- pinned in flake.lock by itself instead of asking every time
vim.lsp.config("nil_ls", {
  settings = { ["nil"] = { nix = { flake = { autoArchive = true } } } },
})

-- Defaults already provided by Neovim: K hover, grn rename, gra code action,
-- grr references, gri implementation, grt type definition, gO document
-- symbols, [d / ]d diagnostics, <C-s> signature help (insert mode).
vim.api.nvim_create_autocmd("LspAttach", {
  callback = function(args)
    local client = assert(vim.lsp.get_client_by_id(args.data.client_id))
    local buf = args.buf

    if client:supports_method("textDocument/completion") then
      vim.lsp.completion.enable(true, client.id, buf, { autotrigger = true })
    end
    if client:supports_method("textDocument/inlayHint") then
      vim.lsp.inlay_hint.enable(true, { bufnr = buf })
    end

    vim.keymap.set("n", "gd", vim.lsp.buf.definition, { buffer = buf, desc = "Go to definition" })
    vim.keymap.set("n", "gD", vim.lsp.buf.declaration, { buffer = buf, desc = "Go to declaration" })
  end,
})

-- Trigger completion manually
vim.keymap.set("i", "<C-Space>", vim.lsp.completion.get, { desc = "LSP completion" })

-- [[ Formatting ]] ------------------------------------------------------------

-- conform picks the formatter by filetype and passes the filename, so
-- prettier works out its own parser. A formatter that isn't on PATH (no
-- prettier in this devShell) is skipped, and anything without one, like
-- Rust, falls back to the language server's formatter.
require("conform").setup({
  formatters_by_ft = {
    nix = { "nixfmt" },
    lua = { "stylua" },
    javascript = { "prettier" },
    javascriptreact = { "prettier" },
    typescript = { "prettier" },
    typescriptreact = { "prettier" },
    json = { "prettier" },
    html = { "prettier" },
    css = { "prettier" },
    scss = { "prettier" },
    markdown = { "prettier" },
  },
  format_on_save = { timeout_ms = 1000, lsp_format = "fallback" },
  -- Outside a devShell, having no formatter is normal; :ConformInfo shows why
  notify_no_formatters = false,
})

-- [[ Statusline ]] ------------------------------------------------------------

-- mode · git, diff, diagnostics · file name · file type, encoding · search
-- count and line:column; colours in the Theme section. Same as the default
-- layout except for the plain line:column position.
local statusline = require("mini.statusline")
statusline.setup({
  content = {
    active = function()
      local mode, mode_hl = statusline.section_mode({ trunc_width = 120 })
      local git = statusline.section_git({ trunc_width = 40 })
      local diff = statusline.section_diff({ trunc_width = 75 })
      local diagnostics = statusline.section_diagnostics({ trunc_width = 75 })
      local lsp = statusline.section_lsp({ trunc_width = 75 })
      local filename = statusline.section_filename({ trunc_width = 140 })
      local fileinfo = statusline.section_fileinfo({ trunc_width = 120 })
      local search = statusline.section_searchcount({ trunc_width = 75 })
      return statusline.combine_groups({
        { hl = mode_hl, strings = { mode } },
        { hl = "MiniStatuslineDevinfo", strings = { git, diff, diagnostics, lsp } },
        "%<", -- truncate from here when narrow
        { hl = "MiniStatuslineFilename", strings = { filename } },
        "%=", -- right-aligned from here
        { hl = "MiniStatuslineFileinfo", strings = { fileinfo } },
        { hl = mode_hl, strings = { search, "%l:%v" } },
      })
    end,
  },
})

-- [[ Picker, explorer, dashboard, popups ]] -----------------------------------

-- snacks.nvim is a collection of independent modules, each off until enabled
-- here. The explorer is built on the picker, so both share one window style.
require("mini.icons").setup() -- file icons, also used by snacks
local snacks = require("snacks")

-- Start screen header: endless doors with a star at the end, like the
-- wallpaper
local doors = table.concat({
  "╭──────────────────────╮",
  "│ ╭──────────────────╮ │",
  "│ │ ╭──────────────╮ │ │",
  "│ │ │ ╭──────────╮ │ │ │",
  "│ │ │ │    ✦     │ │ │ │",
  "│ │ │ │          │ │ │ │",
  "┴─┴─┴─┴──────────┴─┴─┴─┴",
}, "\n")

snacks.setup({
  dashboard = {
    enabled = true,
    preset = {
      header = doors,
      keys = {
        { icon = " ", key = "f", desc = "Find file", action = ":lua Snacks.picker.files()" },
        { icon = " ", key = "/", desc = "Grep", action = ":lua Snacks.picker.grep()" },
        { icon = " ", key = "r", desc = "Recent files", action = ":lua Snacks.picker.recent()" },
        { icon = " ", key = "e", desc = "Explorer", action = ":lua Snacks.picker.explorer()" },
        { icon = " ", key = "q", desc = "Quit", action = ":qa" },
      },
    },
    sections = {
      { section = "header", padding = 2 },
      { section = "keys", gap = 1, padding = 2 },
      { section = "recent_files", cwd = true, limit = 6, padding = 2 },
    },
  },
  notifier = { enabled = true, timeout = 3000 }, -- vim.notify as small popups
  input = { enabled = true }, -- vim.ui.input (e.g. LSP rename) as a popup
  statuscolumn = { enabled = true }, -- signs, folds and git marks in one column
  words = { enabled = true }, -- highlight other uses of the word under the cursor
  quickfile = { enabled = true }, -- `nvim file` shows the file before plugins load
  bigfile = { enabled = true }, -- huge files open without tree-sitter, LSP etc.
  picker = {
    enabled = true,
    sources = {
      -- vim.ui.select (questions from language servers, code actions): wide
      -- enough that a long question in the title isn't cut off
      select = { layout = { layout = { width = 0.7, min_width = 100 } } },
      -- Explorer: a tree in the same centred window as the other pickers,
      -- with a live preview, instead of the default sidebar. It opens at the
      -- directory nvim was started in and closes once a file is opened.
      -- l / h open / close a folder, <cr> opens, Z collapses all,
      -- a / d / r / m / c add / delete / rename / move / copy, ? shows keys.
      explorer = {
        layout = { preset = "default", preview = true },
        follow_file = false,
        auto_close = true,
        jump = { close = true },
        -- The tree remembers open folders between opens and always unfolds
        -- down to the current file; start collapsed instead (same as Z)
        on_show = function(p)
          p:action("explorer_close_all")
        end,
      },
    },
  },
  explorer = { enabled = true }, -- also opens for `nvim .` instead of netrw
  indent = { enabled = true, animate = { enabled = false } },
})

local picker = snacks.picker
local map = vim.keymap.set
map("n", "<leader>e", function()
  picker.explorer()
end, { desc = "File explorer" })
map("n", "<leader>f", function()
  picker.files()
end, { desc = "Find files" })
map("n", "<leader>/", function()
  picker.grep()
end, { desc = "Grep" })
map("n", "<leader>b", function()
  picker.buffers()
end, { desc = "Buffers" })
map("n", "<leader>s", function()
  picker.lsp_symbols()
end, { desc = "Document symbols" })
map("n", "<leader>S", function()
  picker.lsp_workspace_symbols()
end, { desc = "Workspace symbols" })
map("n", "<leader>d", function()
  picker.diagnostics_buffer()
end, { desc = "Diagnostics (buffer)" })
map("n", "<leader>D", function()
  picker.diagnostics()
end, { desc = "Diagnostics (workspace)" })
map("n", "<leader>h", function()
  picker.help()
end, { desc = "Help" })
map("n", "<leader>'", function()
  picker.resume()
end, { desc = "Resume last picker" })
map("n", "<leader>x", function()
  snacks.bufdelete()
end, { desc = "Close buffer (keep the window)" })
-- Renaming in the explorer (r) already updates imports through the
-- language server (snacks.rename); this does the same for the open file.
map("n", "<leader>R", function()
  snacks.rename.rename_file()
end, { desc = "Rename file (updates imports)" })

-- [[ Git ]] -------------------------------------------------------------------

local gitsigns = require("gitsigns")
gitsigns.setup({})
map("n", "]h", function()
  gitsigns.nav_hunk("next")
end, { desc = "Next hunk" })
map("n", "[h", function()
  gitsigns.nav_hunk("prev")
end, { desc = "Previous hunk" })
map("n", "<leader>gp", gitsigns.preview_hunk, { desc = "Preview hunk" })
map("n", "<leader>gr", gitsigns.reset_hunk, { desc = "Reset hunk" })
map("n", "<leader>gb", gitsigns.blame_line, { desc = "Blame line" })

-- [[ Editing ]] ---------------------------------------------------------------

require("mini.ai").setup() -- extra text objects: a (argument), f (call), q (quote), b (bracket)…
require("mini.surround").setup() -- sa / sd / sr: add, delete, replace surroundings
require("mini.pairs").setup() -- auto-close brackets and quotes

-- [[ Key hints ]] -------------------------------------------------------------

local clue = require("mini.clue")
clue.setup({
  triggers = {
    { mode = "n", keys = "<Leader>" },
    { mode = "x", keys = "<Leader>" },
    { mode = "n", keys = "g" },
    { mode = "x", keys = "g" },
    { mode = "n", keys = "z" },
    { mode = "x", keys = "z" },
    { mode = "n", keys = "[" },
    { mode = "n", keys = "]" },
    { mode = "n", keys = "<C-w>" },
    { mode = "n", keys = "'" },
    { mode = "n", keys = "`" },
    { mode = "n", keys = '"' },
    { mode = "x", keys = '"' },
    { mode = "i", keys = "<C-r>" },
    { mode = "c", keys = "<C-r>" },
  },
  clues = {
    { mode = "n", keys = "<Leader>g", desc = "+Git" },
    clue.gen_clues.builtin_completion(),
    clue.gen_clues.g(),
    clue.gen_clues.marks(),
    clue.gen_clues.registers(),
    clue.gen_clues.windows(),
    clue.gen_clues.z(),
  },
  window = { delay = 300 },
})
