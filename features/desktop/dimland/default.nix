{ inputs, ... }:
{
  flake.modules.homeManager.dimland.imports = [
    inputs.dimland.homeManagerModules.dimland
    ./_module.nix
  ];
}
