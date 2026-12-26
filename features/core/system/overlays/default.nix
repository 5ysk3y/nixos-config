{ infraLib, ... }:
let
  module = infraLib.overlaysModule ./_overlay-entries.nix;
in
{
  flake.modules.nixos.overlays = module;
  flake.modules.darwin.overlays = module;

  # Audited alongside each host's own overlays in the overlayAudits flake output
  infra.sharedOverlayEntries."features/core/system/overlays" = ./_overlay-entries.nix;
}
