{ config, ... }:
{
  # What every server shares, whatever it runs on. proxmox-lxc-server
  # imports it and adds the container parts.
  flake.modules.nixos.server-base.imports = [
    config.flake.modules.nixos.firewall-allowlist
    config.flake.modules.nixos.ssh-keys
    ./_module.nix
  ];
}
