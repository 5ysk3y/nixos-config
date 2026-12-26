{ config, ... }:
{
  # What every server shares, whatever it runs on. proxmox-lxc-server and
  # raspberry-pi-server import it and add their platform's parts.
  flake.modules.nixos.server-base.imports = [
    config.flake.modules.nixos.firewall-allowlist
    config.flake.modules.nixos.ssh-keys
    ./_module.nix
    ./_self-report.nix
  ];
}
