local wezterm = require("wezterm")
local act = wezterm.action

local is_macos = wezterm.target_triple:find("apple")

local config = {
  font = wezterm.font_with_fallback({
    "JetBrainsMono Nerd Font",
  }),
  font_size = 12,
  -- Srcery (https://srcery.sh) on pure black for OLED, matching the KDE
  -- colour scheme (home/nixos/SrceryOled.colors)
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

  -- Fully opaque so the OLED-black background renders as true black
  -- regardless of what's behind the window (macos_window_background_blur
  -- has no effect at opacity 1.0, so it's dropped too).
  window_background_opacity = 1.0,

  enable_scroll_bar = false,
  native_macos_fullscreen_mode = true,

  -- Absolute path: GUI apps on macOS start without Nix on PATH. Both NixOS
  -- and nix-darwin put fish here (programs.fish.enable).
  default_prog = { "/run/current-system/sw/bin/fish", "-l" },

  adjust_window_size_when_changing_font_size = false,

  exit_behavior = "Close",
  window_close_confirmation = "NeverPrompt",

  inactive_pane_hsb = {
    saturation = 0.5,
    brightness = 0.5,
  },
}

-- Pane multiplexing: identical on both platforms (CTRL+SHIFT, so it never
-- clashes with Cmd on macOS). Vim-style h/j/k/l
-- for navigation; add ALT to split in that direction instead.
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

-- [[ Workspaces ]] -------------------------------------------------------------
-- One workspace per project / git worktree, each with its own tabs and splits.
-- Switching keeps everything in the others running. New workspaces start as
-- a single shell in the project folder, so direnv loads its devShell.

-- Folders offered as projects: every folder in these roots, plus extras
local project_roots = { wezterm.home_dir .. "/code" }
local extra_projects = { wezterm.home_dir .. "/dotfiles" }

local function basename(path)
  return path:gsub("/+$", ""):match("[^/]+$") or path
end

local function exists(path)
  local f = io.open(path, "r")
  if f then
    f:close()
  end
  return f ~= nil
end

-- Projects under each root, as { dir, name }. A folder with a .git is a
-- project; a folder without one (e.g. ~/code/private) is searched for repos
-- up to `max_nesting` levels down, named by relative path ("private/foo").
-- A top-level folder with no repos inside is a plain project. Linked
-- worktrees (.git is a file) are skipped: they're listed under their repo.
local max_nesting = 1

local function scan(dir, prefix, depth, out)
  local ok, entries = pcall(wezterm.read_dir, dir)
  entries = ok and entries or {}
  table.sort(entries)
  for _, entry in ipairs(entries) do
    local base = basename(entry)
    -- read_dir only succeeds on directories
    if base:sub(1, 1) ~= "." and pcall(wezterm.read_dir, entry) then
      local name = prefix .. base
      if exists(entry .. "/.git/HEAD") then
        table.insert(out, { dir = entry, name = name })
      elseif not exists(entry .. "/.git") then
        local before = #out
        if depth > 0 then
          scan(entry, name .. "/", depth - 1, out)
        end
        if #out == before and prefix == "" then
          table.insert(out, { dir = entry, name = name })
        end
      end
    end
  end
end

local function project_dirs()
  local projects = {}
  for _, root in ipairs(project_roots) do
    scan(root, "", max_nesting, projects)
  end
  for _, dir in ipairs(extra_projects) do
    table.insert(projects, { dir = dir, name = basename(dir) })
  end
  return projects
end

-- Linked worktrees of a repo (the main checkout is the repo itself)
local function worktrees(repo)
  local ok, out = wezterm.run_child_process({ "git", "-C", repo, "worktree", "list", "--porcelain" })
  local paths = {}
  for path in (ok and out or ""):gmatch("worktree ([^\n]+)") do
    if path ~= repo then
      table.insert(paths, path)
    end
  end
  return paths
end

-- Srcery colours for the switcher rows
local c = { fg = "#fce8c3", dim = "#918175", green = "#98bc37", blue = "#68a8e4", magenta = "#ff5c8f" }
local icon = {
  open = "●",
  project = wezterm.nerdfonts.md_folder,
  worktree = wezterm.nerdfonts.dev_git_branch,
}

local function tilde(path)
  local home = wezterm.home_dir
  return path:sub(1, #home) == home and "~" .. path:sub(#home + 1) or path
end

local function workspace_switcher(window, pane)
  -- Collect rows first so names can be padded into a column
  local rows, seen, dir_of = {}, {}, {}
  local function add(row)
    if not seen[row.name] then
      seen[row.name] = true
      table.insert(rows, row)
    end
  end

  local projects = {}
  for _, project in ipairs(project_dirs()) do
    local dir, name = project.dir, project.name
    dir_of[name] = dir
    table.insert(projects, { name = name, cwd = dir, kind = "project" })
    if exists(dir .. "/.git/HEAD") then
      for _, tree in ipairs(worktrees(dir)) do
        local tree_name = name .. ":" .. basename(tree)
        dir_of[tree_name] = tree
        table.insert(projects, { name = tree_name, cwd = tree, kind = "worktree" })
      end
    end
  end

  -- Current workspace first, then the other open ones, then everything else
  local current = wezterm.mux.get_active_workspace()
  add({ name = current, kind = "current" })
  for _, name in ipairs(wezterm.mux.get_workspace_names()) do
    add({ name = name, kind = "open" })
  end
  for _, p in ipairs(projects) do
    add(p)
  end

  local width = 0
  for _, row in ipairs(rows) do
    width = math.max(width, #row.name)
  end

  local style = {
    current = { icon.open, c.green, "current" },
    open = { icon.open, c.blue, "open" },
    project = { icon.project, c.dim, "" },
    worktree = { icon.worktree, c.magenta, "" },
  }
  local choices, targets = {}, {}
  for _, row in ipairs(rows) do
    local s = style[row.kind]
    local path = dir_of[row.name] and tilde(dir_of[row.name]) or ""
    targets[row.name] = row.cwd or false
    table.insert(choices, {
      id = row.name,
      label = wezterm.format({
        { Foreground = { Color = s[2] } },
        { Text = "  " .. s[1] .. "  " },
        { Foreground = { Color = c.fg } },
        { Text = row.name .. string.rep(" ", width - #row.name + 3) },
        { Foreground = { Color = c.dim } },
        { Text = string.format("%-9s %s", s[3], path) },
      }),
    })
  end

  -- The top line is the only free text the selector shows while filtering
  -- (plain text, no colours): use it as the legend, followed by the input
  local legend = string.format(
    "  %s open   %s project   %s worktree     ↵ switch / create   esc close   ❯ ",
    icon.open,
    icon.project,
    icon.worktree
  )

  window:perform_action(
    act.InputSelector({
      title = "Workspaces",
      fuzzy = true,
      fuzzy_description = legend,
      choices = choices,
      action = wezterm.action_callback(function(win, p, id)
        if not id then
          return
        end
        local cwd = targets[id]
        win:perform_action(act.SwitchToWorkspace({ name = id, spawn = cwd and { cwd = cwd } or nil }), p)
      end),
    }),
    pane
  )
end

local workspace_keys = {
  -- Fuzzy list of open workspaces, projects and worktrees
  { key = "o", mods = "CTRL|SHIFT", action = wezterm.action_callback(workspace_switcher) },
}
-- Alt+1..9: jump to tab n (Ctrl+Shift+T opens a tab, Ctrl+Tab cycles)
for i = 1, 9 do
  table.insert(workspace_keys, { key = tostring(i), mods = "ALT", action = act.ActivateTab(i - 1) })
end

-- [[ Status bar ]] -------------------------------------------------------------

-- Branch of the git checkout containing `dir`, read straight from HEAD (this
-- runs every second, so no git process). Handles worktrees, whose .git is a
-- file pointing at the real git dir.
local function git_branch(dir)
  while dir and dir ~= "" do
    local dotgit = dir .. "/.git"
    local head = io.open(dotgit .. "/HEAD", "r")
    if not head then
      local f = io.open(dotgit, "r")
      local gitdir = f and f:read("*a"):match("gitdir: *([^\n]+)")
      if f then
        f:close()
      end
      if gitdir then
        if gitdir:sub(1, 1) ~= "/" then
          gitdir = dir .. "/" .. gitdir
        end
        head = io.open(gitdir .. "/HEAD", "r")
      end
    end
    if head then
      local content = head:read("*l") or ""
      head:close()
      return content:match("^ref: refs/heads/(.+)$") or content:sub(1, 7) -- detached: short hash
    end
    dir = dir:match("^(.*)/[^/]*$")
  end
end

local function pane_cwd(pane)
  local cwd = pane:get_current_working_dir()
  if type(cwd) == "userdata" then
    return cwd.file_path
  end
  return cwd and cwd:gsub("^file://[^/]*", "")
end

-- Desktop notification when fish reports a finished long command (the
-- "notify" user variable, "title\nbody"), but only while this window isn't
-- focused. Done here because this WezTerm doesn't turn the notification
-- escape codes (OSC 9/777) into notifications. Plays a success or failure
-- sound ("✓"/"✗" title).
--
-- On Linux it goes through notify-send rather than WezTerm's own
-- toast_notification: that one can only send "never expire" or a fixed
-- timeout, and Plasma keeps neither in its history. notify-send leaves the
-- popup duration to Plasma and marks the notification as WezTerm's.
wezterm.on("user-var-changed", function(window, _, name, value)
  if name ~= "notify" or window:is_focused() then
    return
  end
  local title, body = value:match("^(.-)\n(.*)$")
  title = title or value
  body = body or ""
  local ok = title:find("^✓") ~= nil

  if is_macos then
    window:toast_notification(title, body, nil, 5000)
    local sound = ok and "Glass" or "Basso"
    wezterm.background_child_process({ "afplay", "/System/Library/Sounds/" .. sound .. ".aiff" })
  else
    wezterm.background_child_process({
      "/run/current-system/sw/bin/notify-send",
      "--app-name=WezTerm",
      "--icon=org.wezfurlong.wezterm",
      "--hint=string:desktop-entry:org.wezfurlong.wezterm",
      title,
      body,
    })
    local sound = ok and "completion-success" or "completion-fail"
    wezterm.background_child_process({
      "/run/current-system/sw/bin/pw-play",
      "/run/current-system/sw/share/sounds/ocean/stereo/" .. sound .. ".oga",
    })
  end
end)

wezterm.on("update-status", function(window, pane)
  window:set_left_status(wezterm.format({
    { Foreground = { Color = "#fbb829" } },
    { Attribute = { Intensity = "Bold" } },
    { Text = "  " .. window:active_workspace() .. "  " },
  }))
  local cwd = pane_cwd(pane)
  local branch = cwd and git_branch(cwd)
  window:set_right_status(branch and wezterm.format({
    { Foreground = { Color = "#ff5c8f" } },
    { Text = wezterm.nerdfonts.dev_git_branch .. " " .. branch .. "  " },
  }) or "")
end)

-- Tabs show their number and the program running in them (nvim, claude, …)
wezterm.on("format-tab-title", function(tab, _, _, _, _, max_width)
  local process = basename(tab.active_pane.foreground_process_name or "")
  local name = process ~= "" and process or tab.active_pane.title
  return wezterm.truncate_right(" " .. (tab.tab_index + 1) .. " " .. name .. " ", max_width)
end)

if is_macos then
  -- Treat Option as Meta (send escape sequences) instead of composing accented chars
  config.send_composed_key_when_left_alt_is_pressed = false
  config.send_composed_key_when_right_alt_is_pressed = false

  config.keys = {
    -- Option+Left/Right: word navigation
    { key = "LeftArrow", mods = "OPT", action = act.SendKey({ key = "b", mods = "ALT" }) },
    { key = "RightArrow", mods = "OPT", action = act.SendKey({ key = "f", mods = "ALT" }) },
    -- Option+Backspace: delete word
    { key = "Backspace", mods = "OPT", action = act.SendKey({ key = "w", mods = "CTRL" }) },
  }
else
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
end

for _, k in ipairs(pane_keys) do
  table.insert(config.keys, k)
end
for _, k in ipairs(workspace_keys) do
  table.insert(config.keys, k)
end

return config
