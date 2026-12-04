{ config, ... }:
{
  flake.modules.nixos.vaultwarden.imports = [
    config.flake.modules.nixos.firewall-allowlist
    config.flake.modules.nixos.restic-backup
    ./_module.nix
  ];
}
