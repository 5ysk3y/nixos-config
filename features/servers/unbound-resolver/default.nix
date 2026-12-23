{ config, ... }:
{
  flake.modules.nixos.unbound-resolver.imports = [
    config.flake.modules.nixos.firewall-allowlist
    config.flake.modules.nixos.server-base
    ./_module.nix
  ];
}
