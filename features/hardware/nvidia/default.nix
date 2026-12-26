_: {
  flake.modules.nixos.nvidia = ./_module.nix;

  # The temporary driver patch in ./_module.nix, audited in the overlayAudits
  # flake output
  infra.sharedOverlayEntries."features/hardware/nvidia" = ./_overlay-entries.nix;
}
