-- Git signs, editing helpers and key hints

local map = vim.keymap.set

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
