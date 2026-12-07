{ inputs, lib, ... }:
{
  flake.modules = {
    nixos.attic-client = lib.modules.importApply ./_nixos.nix { inherit inputs; };
    darwin.attic-client = ./_darwin.nix;
    homeManager.attic-client = ./_home.nix;
  };
}
