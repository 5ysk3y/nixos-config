{ inputs, lib, ... }:
{
  flake.modules.nixos.restic-backup = lib.modules.importApply ./_module.nix { inherit inputs; };
}
