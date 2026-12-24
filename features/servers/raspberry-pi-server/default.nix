{ config, ... }:
{
  # Its staging image, for the first boot of a new Pi, is hosts/images/pi-staging
  flake.modules.nixos.raspberry-pi-server.imports = [
    config.flake.modules.nixos.server-base
    ./_module.nix
  ];

  # Temporary workarounds in ./_module.nix, audited in the overlayAudits
  # flake output
  infra.sharedOverlayEntries."features/servers/raspberry-pi-server" = ./_overlay-entries.nix;
}
