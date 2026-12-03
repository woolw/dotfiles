# Neovim as a self-contained Home Manager module: the editor, its plugins and
# tree-sitter grammars (all pinned by flake.lock), plus the plain-Lua config in
# nvim/ symlinked to ~/.config/nvim.
#
# Language servers and formatters are deliberately not part of this module:
# nvim/init.lua enables whichever servers it finds on PATH, so they come from
# a project's devShell (via direnv) or from the importing config's packages.
#
# Use it from this repo with `imports = [ ../modules/neovim.nix ];`, or from
# another flake via this flake's `homeModules.neovim` output.
{ pkgs, ... }:

{
  programs.neovim = {
    enable = true;
    viAlias = true;
    vimAlias = true;
    # Load HM's generated Lua through the wrapper so it never writes
    # ~/.config/nvim/init.lua, which is ours (the symlinked nvim/ directory)
    sideloadInitLua = true;
    withPython3 = false;
    withRuby = false;
    plugins = with pkgs.vimPlugins; [
      (nvim-treesitter.withPlugins (
        p: with p; [
          bash
          css
          diff
          git_rebase
          gitcommit
          html
          javascript
          json
          lua
          markdown
          markdown_inline
          nix
          query
          regex
          rust
          scss
          sql
          toml
          tsx
          typescript
          vim
          vimdoc
          yaml
        ]
      ))
      nvim-lspconfig
      conform-nvim
      gitsigns-nvim
      mini-nvim
      onedark-nvim
      snacks-nvim
    ];
    # The picker searches with ripgrep and fd
    extraPackages = with pkgs; [
      ripgrep
      fd
    ];
  };

  xdg.configFile."nvim".source = ../../nvim;
}
