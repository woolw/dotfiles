-- Interface: statusline, and snacks (pickers, explorer, start screen, popups)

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

