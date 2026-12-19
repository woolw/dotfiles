-- Workspaces: one per project / git worktree, with a fuzzy switcher
-- (Ctrl+Shift+O) and Alt+1..9 for tabs. Returns the key bindings.

local wezterm = require("wezterm")
local act = wezterm.action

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

return workspace_keys
