{ inputs, lib, ... }:
{
  flake.modules.homeManager.gaming = ./_home.nix;
  flake.modules.nixos.gaming = lib.modules.importApply ./_nixos.nix { inherit inputs; };
}
