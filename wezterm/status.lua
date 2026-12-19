-- Status bar (workspace, git branch), tab titles and the desktop
-- notification for finished long commands. Only registers event handlers.

local wezterm = require("wezterm")

local function basename(path)
  return path:gsub("/+$", ""):match("[^/]+$") or path
end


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
-- It goes through notify-send rather than WezTerm's own toast_notification:
-- that one can only send "never expire" or a fixed timeout, and Plasma keeps
-- neither in its history. notify-send leaves the popup duration to Plasma and
-- marks the notification as WezTerm's.
wezterm.on("user-var-changed", function(window, _, name, value)
  if name ~= "notify" or window:is_focused() then
    return
  end
  local title, body = value:match("^(.-)\n(.*)$")
  title = title or value
  body = body or ""
  local ok = title:find("^✓") ~= nil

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
