{
  config,
  inputs,
  lib,
  ...
}:
{
  # No home-manager, no sops-nix, no YubiKey — see flake-parts/platforms/nixos.nix
  # for what this kind skips.
  infra.hosts.attic = {
    kind = "nixos-minimal";
    system = "x86_64-linux";

    systemModule = lib.modules.importApply ./system.nix { inherit inputs; };

    systemProfiles = with config.infra.profiles.nixos; [
      base
      lxc-server
    ];
  };
}
