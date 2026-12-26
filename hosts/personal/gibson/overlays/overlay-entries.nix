# Single source of truth for gibson's overlays and their audit metadata.
#
# Every entry in `tracked` must be either:
#   - exempt = true   — a deliberate opt-out, for an entry with nothing of
#                        its own to track (one coupled to another entry, or
#                        a diagnostic)
#   - meta = { ... }   — audit metadata, read by
#                        flake-parts/exports/overlay-audits.nix and checked
#                        by both the pre-commit hook and the weekly CI audit
#
# To track a temporary workaround that isn't an overlay, leave `overlay` out
# and set `meta.trackingOnly = true`, with `notes` saying what to remove. See
# features/servers/raspberry-pi-server/_overlay-entries.nix.
#
# A `nixpkgs-version` entry stops applying by itself once the locked nixpkgs
# reaches its threshold, and warns until it's removed. That way the weekly
# flake.lock bump that ships the fix doesn't fail on the override. An exempt
# entry that only exists to support one of these sets
# `coupledTo = "<that entry's id>"` to stop applying with it.
#
# An entry with neither fails evaluation (validateTrackedList in
# overlay-audits.nix), so no override applied from here goes unaudited.
#
# Cross-referencing another tracked entry's overridden value must use
# `final.<key>`, never `prev.<key>` — `final` is always the fully-resolved
# fixed point regardless of list order; `prev` only reflects entries earlier
# in this same list.
_: {
  permanent = _final: _prev: { };

  tracked = [
    {
      id = "bitwarden-desktop";
      meta = {
        strategy = "nixpkgs-issue";
        description = "Fixes an issue with bitwarden holding hibernation lock, preventing the system from entering hibernation";
        evalAttr = "bitwarden-desktop";
        systems = [ "x86_64-linux" ];
        trackingIssues = [
          {
            repo = "bitwarden/clients";
            number = 21661;
          }
        ];
        notes = "No upstream fix is proposed yet";
      };
      # Wrapped rather than overrideAttrs'd: changing the package's own
      # derivation turns every bitwarden release into a full source build,
      # where wrapping the cached package only builds this small wrapper.
      overlay = _final: prev: {
        bitwarden-desktop = prev.symlinkJoin {
          inherit (prev.bitwarden-desktop) pname version meta;
          paths = [ prev.bitwarden-desktop ];
          nativeBuildInputs = [ prev.makeWrapper ];
          postBuild = ''
            wrapProgram $out/bin/bitwarden \
                --set SECURE_KEY_CONTAINER_BACKEND keyctl
          '';
        };
      };
    }
    {
      id = "rivalcfg";
      meta = {
        strategy = "nixpkgs-pr";
        description = "Builds rivalcfg with flit-core 3, as it doesn't accept the flit-core 4 nixpkgs moved to";
        evalAttr = "rivalcfg";
        systems = [ "x86_64-linux" ];
        trackingPRs = [
          {
            repo = "NixOS/nixpkgs";
            numbers = [ 607451 ];
          }
        ];
      };
      overlay = _final: prev: {
        rivalcfg = prev.rivalcfg.overridePythonAttrs (_: {
          build-system = [ prev.python3Packages.flit-core_3 ];
        });
      };
    }
    {
      id = "gnustep-base";
      meta = {
        strategy = "nixpkgs-pr";
        description = "Backports the fix for gnustep-base failing to configure with Clang 23";
        evalAttr = "gnustep-base";
        systems = [ "x86_64-linux" ];
        trackingPRs = [
          {
            repo = "NixOS/nixpkgs";
            numbers = [ 607236 ];
          }
        ];
        notes = "The override steps aside with a warning once the locked nixpkgs carries the fix.";
      };
      # Reaches gibson through hardware.enableAllFirmware: unar, which needs
      # gnustep-base, unpacks the facetimehd-calibration firmware.
      # The patches are the two the nixpkgs fix adds. Applying them twice
      # would fail the build, so they're left out once nixpkgs has them.
      overlay = _final: prev: {
        gnustep-base = prev.gnustep-base.overrideAttrs (
          old:
          let
            inherit (prev) lib;
            alreadyFixed = lib.any (p: lib.hasInfix "4a61eee44f537e5f83f68d447c29a6e5b6e40fdc" (p.name or "")) (
              old.patches or [ ]
            );
          in
          if alreadyFixed then
            lib.warn
              "overlay gnustep-base: nixpkgs already has the Clang 23 fix, so it no longer applies; remove it"
              { }
          else
            {
              patches = (old.patches or [ ]) ++ [
                (prev.fetchpatch {
                  url = "https://github.com/gnustep/libs-base/commit/bace6f54fd5fb882cb3adc79c87cc82d5c6d9c70.patch";
                  hash = "sha256-+dYOpMulyB2A4O2yILrE0EhrerEmhmN1jY4xwgdxcYo=";
                })
                (prev.fetchpatch {
                  url = "https://github.com/gnustep/libs-base/commit/4a61eee44f537e5f83f68d447c29a6e5b6e40fdc.patch";
                  hash = "sha256-f3v4JxHnUnIoyfecXx4B051OKyWXLLpHrUZbP9N4WYI=";
                })
              ];
            }
        );
      };
    }
  ];
}
