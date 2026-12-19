-- Languages: tree-sitter, language servers and formatting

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

