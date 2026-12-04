# Single source of truth for the system-wide (cross-host) overlays and their
# audit metadata. See hosts/personal/gibson/overlays/overlay-entries.nix for the full
# convention explanation. Kept underscore-prefixed like the other files in
# this directory, per the dendritic convention of excluding it from
# import-tree's flake-parts module discovery.
#
# An entry may also carry `permittedInsecurePackages`, which ./_module.nix
# merges into nixpkgs.config, so a permit is removed together with the entry
# that justifies it.
{ inputs }:
{
  permanent = _final: _prev: { };

  tracked = [
    {
      id = "qutebrowser";
      meta = {
        strategy = "nixpkgs-pr";
        evalAttr = "qutebrowser";
        description = "Implements FIDO2 support awaiting upstream merging";
        systems = [
          "aarch64-darwin"
          "x86_64-linux"
        ];
        evalHosts = [
          "gibson"
          "macbook"
        ];
        trackingPRs = [
          {
            repo = "qutebrowser/qutebrowser";
            numbers = [ 8642 ];
          }
        ];
        notes = "Coupled removal: delete the qutebrowser-fido2-pr flake input and ./patches/qutebrowser-webauth-states.patch with this entry.";
      };
      # qutebrowser built from the unmerged FIDO2 PR's head branch (the
      # qutebrowser-fido2-pr flake input), so each flake.lock bump picks up
      # the PR's latest revision. Remove once upstream merges the PR.
      overlay = _final: prev: {
        qutebrowser = prev.qutebrowser.overrideAttrs (old: {
          version = "unstable-${builtins.substring 0 8 inputs.qutebrowser-fido2-pr.lastModifiedDate}";
          src = inputs.qutebrowser-fido2-pr;
          # Fixes the PR's Discovery check on PyQt6-WebEngine 6.11, which
          # doesn't name WebAuthUxState.Discovery. The check returns False
          # there, so a Discovery state falls through to Unreachable, and the
          # patch matches it by value instead.
          # Applied here rather than through `patches`, so a PR update that
          # merges or rewrites this code fails the build with a message
          # saying which, instead of failing the same way for both or
          # applying with fuzz onto changed code.
          prePatch = (old.prePatch or "") + ''
            webauthPatch=${./patches/qutebrowser-webauth-states.patch}
            if patch -p1 --dry-run --fuzz=0 --force --silent < "$webauthPatch" >/dev/null; then
              patch -p1 --fuzz=0 --force < "$webauthPatch"
            elif patch -p1 -R --dry-run --fuzz=0 --force --silent < "$webauthPatch" >/dev/null; then
              echo "qutebrowser-webauth-states.patch: the FIDO2 PR already contains this fix." >&2
              echo "Drop the patch and its prePatch from the qutebrowser overlay." >&2
              exit 1
            else
              echo "qutebrowser-webauth-states.patch: the FIDO2 PR changed the WebAuth state handler." >&2
              echo "Review the PR's webenginetab.py and update or drop the patch." >&2
              exit 1
            fi
          '';
        });
      };
    }
  ];
}
