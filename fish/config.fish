# ==========================
#  Portable Fish Config
# ==========================
# Sourced for interactive shells by Home Manager (home/shared/default.nix),
# straight from the repo, so edits apply to new shells without a rebuild.
#
# Fish already covers what the zshrc used to set up: autosuggestions, syntax
# highlighting, completions, colored ls/grep, ll/la, `..` as cd.
set -g fish_greeting

# --- Environment ---
set -gx EDITOR nvim
set -gx VISUAL nvim

# --- Prompt ---
# user@host ~/path [branch] >   (">" turns red when the last command failed)
function fish_prompt
    set -l last_status $status
    echo -n -s \
        (set_color cyan) $USER (set_color normal) @ \
        (set_color green) (prompt_hostname) ' ' \
        (set_color yellow) (prompt_pwd --dir-length 0) \
        (set_color magenta) (fish_git_prompt ' [%s]') ' ' \
        (set_color (test $last_status -eq 0 && echo green || echo red)) '>' \
        (set_color normal) ' '
end

# --- Notifications ---
# When a command that ran for 10 s or more finishes, tell WezTerm through the
# "notify" user variable; wezterm/wezterm.lua turns it into a desktop
# notification while its window isn't focused. Full-screen and interactive
# programs are skipped: leaving them isn't news.
function _notify_long_command --on-event fish_postexec
    set -l last_status $status
    test $CMD_DURATION -ge 10000; or return
    set -q WEZTERM_PANE; or return
    set -l program (string split -f1 ' ' -- $argv[1])
    contains -- $program nvim vim vi less man ssh gitui htop btop top watch claude; and return

    set -l seconds (math --scale 0 $CMD_DURATION / 1000)
    set -l took (math --scale 0 $seconds / 60)m(math $seconds % 60)s
    test $seconds -lt 60; and set took {$seconds}s
    set -l title "✓ $program finished"
    test $last_status -ne 0; and set title "✗ $program failed (exit $last_status)"
    set -l body "$(string shorten -m 80 -- $argv[1]) · $took"
    printf '\e]1337;SetUserVar=notify=%s\a' (printf '%s\n%s' $title $body | base64 | string join '')
end

# --- Keybindings ---
# Emacs-style is the default. Ctrl+Backspace arrives as ctrl-h without the
# kitty keyboard protocol, and as ctrl-backspace with it.
function fish_user_key_bindings
    bind ctrl-h backward-kill-word
    bind ctrl-backspace backward-kill-word
end

# --- OS-specific ---
switch (uname)
    case Linux
        # Rebuilds capture the monitor EDID first (scripts/capture-edid), build
        # with nh (build tree and package diff), then activate quietly: nh
        # always prints the whole activation log, so _nixos_switch shows it
        # only if activation fails. Don't prefix with sudo; it asks itself.
        # After a switch, Plasma settings are applied right away instead of at
        # the next login.
        function nix-rebuild
            ~/dotfiles/scripts/capture-edid
            _nixos_switch $argv
        end
        function nix-update
            ~/dotfiles/scripts/capture-edid
            _nixos_switch --update $argv
        end
        function _nixos_switch
            set -l dir (mktemp -d)
            set -l system $dir/result
            set -l log $dir/activation.log
            nh os build ~/dotfiles -H nixos --out-link $system $argv; or begin
                rm -rf $dir
                return 1
            end
            if sudo nix-env --profile /nix/var/nix/profiles/system --set $system >$log 2>&1
                and sudo $system/bin/switch-to-configuration switch >>$log 2>&1
                echo "✓ Switched to the new configuration"
                rm -rf $dir
                _plasma_apply
            else
                set -l status_code $status
                cat $log
                echo "✗ Activation failed (log above, kept at $log)"
                rm -f $system
                return $status_code
            end
        end
        # plasma-manager writes desktop and panel settings on a rebuild, but
        # applies them with scripts that normally run at login. Running them
        # now only reruns the ones that changed since their last run. KWin
        # reads kwinrc (effects, window rules) only at login, so it is told
        # to reload it as well. The rounded-corners effect keeps the colours
        # it loaded with, so it is reloaded on top.
        function _plasma_apply
            set -l scripts ~/.local/share/plasma-manager/run_all.sh
            if set -q KDE_FULL_SESSION; and test -x $scripts
                $scripts >/dev/null
                qdbus org.kde.KWin /KWin reconfigure >/dev/null 2>&1
                for call in unloadEffect loadEffect
                    qdbus org.kde.KWin /Effects org.kde.kwin.Effects.$call kwin4_effect_shapecorners >/dev/null 2>&1
                end
                # plasmashell keeps the widget code it loaded first, so it is
                # restarted when one of the own widgets (home/nixos/plasmoids)
                # changed since the last rebuild
                set -l widgets (path resolve ~/.local/share/plasma/plasmoids/dev.woolw.* | string join " ")
                set -l state ~/.local/state/plasma-own-widgets
                if test "$widgets" != "$(cat $state 2>/dev/null)"
                    systemctl --user restart plasma-plasmashell
                    mkdir -p (path dirname $state)
                    echo $widgets >$state
                end
            end
        end
        function nix-gc
            ~/dotfiles/scripts/capture-edid
            nh clean all; and nh os boot ~/dotfiles -H nixos
        end
        # One-shot reboots into the firmware setup, or into the Windows
        # dual-boot (systemd-boot auto-detected entry)
        alias reboot-uefi 'systemctl reboot --firmware-setup'
        alias reboot-windows 'systemctl reboot --boot-loader-entry=auto-windows'
        # Ask for SSH key passphrases with Plasma's ksshaskpass (SSH_ASKPASS,
        # set by NixOS) even in a terminal: it keeps them in KWallet, which
        # PAM unlocks at login, so loading the key needs no typing
        set -gx SSH_ASKPASS_REQUIRE prefer
    case Darwin
        function nix-rebuild
            nh darwin switch ~/dotfiles -H darwin $argv
        end
        function nix-update
            nh darwin switch --update ~/dotfiles -H darwin $argv; and brew upgrade
        end
        function nix-gc
            nh clean all
        end
end

# --- SSH Agent ---
set -gx SSH_AUTH_SOCK ~/.ssh/ssh_auth_sock
# Probe the socket itself rather than looking for any ssh-agent process:
# exit 0 = agent has keys, 1 = agent without keys, 2 = nothing answering.
# A stale socket file left by a dead agent would make `ssh-agent -a` fail to
# bind, so clear it first.
ssh-add -l >/dev/null 2>&1
set -l agent_status $status
if test $agent_status -eq 2
    rm -f $SSH_AUTH_SOCK
    ssh-agent -a $SSH_AUTH_SOCK >/dev/null
end
# Load every IdentityFile from ~/.ssh/config (set per machine in Home
# Manager) into an empty agent, so libssh2-based tools (e.g. gitui) that
# don't read the config can still authenticate.
if test $agent_status -ne 0; and test -r ~/.ssh/config
    set -l keys (string match -rgi '^\s*IdentityFile\s+(\S+)' <~/.ssh/config |
        string replace -r '^~' $HOME | path filter -f)
    set -q keys[1]; and ssh-add -q $keys 2>/dev/null
end
