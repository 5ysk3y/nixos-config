{ inputs, lib, ... }:
{
  flake.modules = {
    darwin.macos = ./_darwin.nix;
    homeManager.macos = lib.modules.importApply ./_home.nix { inherit inputs; };
  };
}
