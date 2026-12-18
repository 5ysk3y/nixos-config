{ inputs, lib, ... }:
{
  flake.modules.homeManager = {
    base = ./_base.nix;
    git = ./_git.nix;
    gpg = ./_gpg.nix;
    nix-settings = lib.modules.importApply ./_nix-settings.nix { inherit inputs; };
    ssh = ./_ssh.nix;
    zoxide = ./_zoxide.nix;
    zsh = lib.modules.importApply ./_zsh.nix { inherit inputs; };
  };
}
