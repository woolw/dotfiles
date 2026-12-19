-- Neovim — plain Lua, linked to ~/.config/nvim by Home Manager.
-- Plugins, tree-sitter grammars, language servers and formatters all come
-- from Nix (home/neovim.nix, home/default.nix), so there is no plugin manager
-- and no mason here. Add a plugin there, rebuild, then configure it in one of
-- the modules below (lua/config/). Check the setup with :checkhealth.

require("config.options") -- editor behaviour, leader key
require("config.theme") -- Srcery colours and highlight tweaks
require("config.languages") -- tree-sitter, language servers, formatting
require("config.ui") -- statusline, pickers, explorer, start screen, popups
require("config.editing") -- git signs, text objects, key hints
