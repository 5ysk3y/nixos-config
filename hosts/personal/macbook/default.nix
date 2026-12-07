{
  config,
  inputs,
  lib,
  ...
}:
{
  infra.hosts.macbook = {
    kind = "darwin";
    system = "aarch64-darwin";

    systemModule = lib.modules.importApply ./system.nix { inherit inputs; };
    homeModule = lib.modules.importApply ./home.nix { inherit inputs; };
    overlayEntries = ./overlays/overlay-entries.nix;

    systemProfiles = with config.infra.profiles.darwin; [
      base
      personal
      desktop
    ];

    homeProfiles = with config.infra.profiles.homeManager; [
      common
      personal
      darwin
    ];
  };
}
