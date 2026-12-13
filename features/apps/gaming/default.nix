{
  infraLib,
  inputs,
  lib,
  ...
}:
{
  flake.modules.homeManager.gaming = ./_home.nix;
  # The overlay is applied at system level on purpose: with
  # home-manager.useGlobalPkgs = true, an nixpkgs.overlays set in a Home
  # Manager module has no effect.
  flake.modules.nixos.gaming.imports = [
    (infraLib.overlaysModule ./_overlay-entries.nix)
    (lib.modules.importApply ./_nixos.nix { inherit inputs; })
  ];

  # Audited alongside each host's own overlays in the overlayAudits flake output
  infra.sharedOverlayEntries."features/apps/gaming" = ./_overlay-entries.nix;
}
