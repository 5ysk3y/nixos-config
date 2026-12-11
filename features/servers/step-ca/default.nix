{ config, ... }:
{
  flake.modules.nixos.step-ca.imports = [
    config.flake.modules.nixos.firewall-allowlist
    ./_module.nix
  ];
}
