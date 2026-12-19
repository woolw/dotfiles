local wezterm = require("wezterm")
local act = wezterm.action

local config = {
  font = wezterm.font_with_fallback({
    "JetBrainsMono Nerd Font",
  }),
  font_size = 12,
  -- Srcery (https://srcery.sh) on pure black for OLED, matching the KDE
  -- colour scheme (home/theme/SrceryOled.colors)
  colors = {
    foreground = "#fce8c3",
    background = "#000000",
    cursor_bg = "#fbb829",
    cursor_fg = "#000000",
    cursor_border = "#fbb829",
    selection_fg = "#fce8c3",
    selection_bg = "#303030",
    scrollbar_thumb = "#303030",
    split = "#303030",
    ansi = { "#1c1b19", "#ef2f27", "#519f50", "#fbb829", "#2c78bf", "#e02c6d", "#0aaeb3", "#baa67f" },
    brights = { "#918175", "#f75341", "#98bc37", "#fed06e", "#68a8e4", "#ff5c8f", "#2be4d0", "#fce8c3" },
    tab_bar = {
      background = "#000000",
      active_tab = { bg_color = "#303030", fg_color = "#fce8c3" },
      inactive_tab = { bg_color = "#000000", fg_color = "#918175" },
      inactive_tab_hover = { bg_color = "#1c1b19", fg_color = "#fce8c3" },
    },
  },

  -- Slim bottom bar: workspace on the left, tabs, git branch on the right
  -- (see the status section below)
  enable_tab_bar = true,
  use_fancy_tab_bar = false,
  tab_bar_at_bottom = true,
  hide_tab_bar_if_only_one_tab = false, -- always show the workspace name
  show_new_tab_button_in_tab_bar = false,
  tab_max_width = 24,
  window_decorations = "TITLE | RESIZE",
  hide_mouse_cursor_when_typing = true,

  window_padding = {
    left = 6,
    right = 6,
    top = 4,
    bottom = 4,
  },

  initial_rows = 32,
  initial_cols = 120,

  -- Slightly see-through. Only cells with the default background are, so
  -- Neovim clears its own background (nvim/init.lua) to let this through.
  window_background_opacity = 0.8,

  enable_scroll_bar = false,

  -- Fish from the system profile (programs.fish.enable in modules/base.nix)
  default_prog = { "/run/current-system/sw/bin/fish", "-l" },

  adjust_window_size_when_changing_font_size = false,

  exit_behavior = "Close",
  window_close_confirmation = "NeverPrompt",

  inactive_pane_hsb = {
    saturation = 0.5,
    brightness = 0.5,
  },
}

-- Pane multiplexing on CTRL+SHIFT. Vim-style h/j/k/l for navigation; add
-- ALT to split in that direction instead.
local pane_keys = {
  { key = "h", mods = "CTRL|SHIFT", action = act.ActivatePaneDirection("Left") },
  { key = "j", mods = "CTRL|SHIFT", action = act.ActivatePaneDirection("Down") },
  { key = "k", mods = "CTRL|SHIFT", action = act.ActivatePaneDirection("Up") },
  { key = "l", mods = "CTRL|SHIFT", action = act.ActivatePaneDirection("Right") },

  { key = "h", mods = "CTRL|SHIFT|ALT", action = act.SplitPane({ direction = "Left" }) },
  { key = "j", mods = "CTRL|SHIFT|ALT", action = act.SplitPane({ direction = "Down" }) },
  { key = "k", mods = "CTRL|SHIFT|ALT", action = act.SplitPane({ direction = "Up" }) },
  { key = "l", mods = "CTRL|SHIFT|ALT", action = act.SplitPane({ direction = "Right" }) },

  { key = "z", mods = "CTRL|SHIFT", action = act.TogglePaneZoomState },
  { key = "w", mods = "CTRL|SHIFT", action = act.CloseCurrentPane({ confirm = false }) },
}

-- Workspaces and the status bar live in their own files next to this one
local workspace_keys = require("workspaces")
require("status")

config.keys = {
  -- Ctrl+C copies if text is selected and sends SIGINT otherwise
  -- (Ctrl+Shift+C always copies).
  {
    key = "c",
    mods = "CTRL",
    action = wezterm.action_callback(function(window, pane)
      local sel = window:get_selection_text_for_pane(pane)
      if sel and #sel > 0 then
        window:perform_action(act.CopyTo("Clipboard"), pane)
      else
        window:perform_action(act.SendKey({ key = "c", mods = "CTRL" }), pane)
      end
    end),
  },
}

for _, k in ipairs(pane_keys) do
  table.insert(config.keys, k)
end
for _, k in ipairs(workspace_keys) do
  table.insert(config.keys, k)
end

return config
