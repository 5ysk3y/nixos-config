{ inputs, lib, ... }:
{
  flake.modules.homeManager.doomemacs = lib.modules.importApply ./_module.nix { inherit inputs; };
}
