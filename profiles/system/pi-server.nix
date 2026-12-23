# Servers running on a Raspberry Pi from an SD card, deployed with
# bootstrap/deploy.sh. Each host adds its own role's features in system.nix.
{ config, ... }:
{
  infra.profiles.nixos.pi-server = {
    imports = with config.flake.modules.nixos; [
      raspberry-pi-server
    ];
  };
}
