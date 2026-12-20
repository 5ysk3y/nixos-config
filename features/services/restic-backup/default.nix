{ inputs, lib, ... }:
{
  flake.modules = {
    nixos.restic-backup = lib.modules.importApply ./_nixos.nix { inherit inputs; };
    darwin.restic-backup = ./_darwin.nix;
  };
}
