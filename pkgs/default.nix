{ pkgs }:
with pkgs;
{
  build-nix-pkg-update = callPackage ./build-nix-pkg-update { };
  check-duplicate-flake-deps = callPackage ./check-duplicate-flake-deps { };
  find-file-up-tree = callPackage ./find-file-up-tree { };
  gh-clone-all = callPackage ./gh-clone-all { };
  rofi-chrome-profile-launcher = callPackage ./rofi-chrome-profile-launcher { };
  swap-audio-output = callPackage ./swap-audio-output { };
  tailnet-dns-sync = callPackage ./tailnet-dns-sync { };
  tmux-kill-and-attach = callPackage ./tmux-kill-and-attach { };
  worktree-helper = callPackage ./worktree-helper { };
}
