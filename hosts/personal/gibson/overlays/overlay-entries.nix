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
  ];
}
