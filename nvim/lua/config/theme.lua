-- Theme: Srcery on true black, plus highlight tweaks for the statusline,
-- floating windows and snacks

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

