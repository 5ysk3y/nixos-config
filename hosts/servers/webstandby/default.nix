{
  config,
  inputs,
  lib,
  ...
}:
{
  infra.hosts.webstandby = {
    kind = "nixos-minimal";
    system = "x86_64-linux";

    systemModule = lib.modules.importApply ./system.nix { inherit inputs; };

    systemProfiles = with config.infra.profiles.nixos; [
      base
      lxc-server
    ];
  };
}
