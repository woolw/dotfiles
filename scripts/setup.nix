{
  writeShellApplication,
  gum,
  jq,
  gawk,
  gnugrep,
  util-linux,
  cryptsetup,
  gptfdisk,
  dosfstools,
  e2fsprogs,
  xkcdpass,
  sbctl,
  git,
}:

# `nix run .#setup`: see scripts/setup.sh. writeShellApplication runs
# shellcheck at build time. systemd tools (bootctl, systemd-cryptenroll,
# udevadm) and sudo come from the running system, so they match its kernel
# and wrappers.
writeShellApplication {
  name = "setup";
  runtimeInputs = [
    gum
    jq
    gawk
    gnugrep
    util-linux
    cryptsetup
    gptfdisk
    dosfstools
    e2fsprogs
    xkcdpass
    sbctl
    git
  ];
  text = builtins.readFile ./setup.sh;
}
