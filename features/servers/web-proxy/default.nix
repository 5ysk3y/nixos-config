{ config, ... }:
{
  flake.modules.nixos.web-proxy.imports = [
    config.flake.modules.nixos.firewall-allowlist
    ./_module.nix
  ];
}
