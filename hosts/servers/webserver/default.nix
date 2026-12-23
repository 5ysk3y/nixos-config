{
  config,
  inputs,
  lib,
  ...
}:
{
  infra.hosts.webserver = {
    kind = "nixos-minimal";
    system = "aarch64-linux";

    systemModule = lib.modules.importApply ./system.nix { inherit inputs; };

    systemProfiles = with config.infra.profiles.nixos; [
      base
      pi-server
    ];
  };
}
