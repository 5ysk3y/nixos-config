# The overlays every host gets, and their audit metadata. See
# hosts/personal/gibson/overlays/overlay-entries.nix for the convention.
# The _ prefix keeps import-tree from loading it as a flake-parts module.
#
# An entry may also carry `permittedInsecurePackages`, which ./_module.nix
# merges into nixpkgs.config, so a permit is removed together with the entry
# that justifies it.
{ inputs }:
{
  permanent = _final: _prev: { };

  tracked = [
    {
      id = "qutebrowser-pykeepass";
      meta = {
        # No upstream issue or PR covers this yet, so it goes by version. If
        # nixpkgs fixes 4.2.0 itself, the edit below just finds nothing.
        strategy = "nixpkgs-version";
        attr = "python3Packages.pykeepass.version";
        threshold = "4.2.1";
        evalAttr = "qutebrowser";
        description = "Drops a pykeepass test assertion that pyotp 2.12 breaks, so qutebrowser builds";
        systems = [
          "aarch64-darwin"
          "x86_64-linux"
        ];
        evalHosts = [
          "gibson"
          "macbook"
        ];
        notes = "Check that the new pykeepass builds with the locked pyotp. If its test_find_entries_by_otp still fails, raise the threshold instead of removing this.";
      };
      # pyotp 2.12 refuses secrets under 80 bits, and the one in pykeepass's
      # test database is shorter. Only the assertion that generates a code
      # from it goes; the rest of the test still runs.
      # Overridden for qutebrowser alone, its only user here. An override in
      # pythonPackagesExtensions would recurse, as the version check above
      # reads the package set it changes. Must stay ahead of the qutebrowser
      # entry, which builds on this one.
      overlay = _final: prev: {
        qutebrowser = prev.qutebrowser.override {
          python3 = prev.python3 // {
            pkgs = prev.python3.pkgs.overrideScope (
              _pyFinal: pyPrev: {
                pykeepass = pyPrev.pykeepass.overridePythonAttrs (old: {
                  postPatch = (old.postPatch or "") + ''
                    substituteInPlace tests/tests.py --replace-quiet \
                      "self.assertEqual(len(pyotp.parse_uri(results[0].otp).now()), 6)" \
                      "pass  # secret too short for pyotp 2.12"
                  '';
                });
              }
            );
          };
        };
      };
    }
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
    {
      id = "mcp-nixos";
      meta = {
        strategy = "nixpkgs-issue";
        evalAttr = "mcp-nixos";
        description = "Skips tests that fail in fastmcp, and in anthropic on macOS, so mcp-nixos builds";
        systems = [
          "aarch64-darwin"
          "x86_64-linux"
        ];
        evalHosts = [
          "gibson"
          "macbook"
        ];
        trackingIssues = [
          {
            repo = "NixOS/nixpkgs";
            number = 607352;
          }
        ];
        notes = "The issue only covers fastmcp. Before removing this, check that anthropic builds on macOS too, or keep that part.";
      };
      # mcp now stores an extra `issuer` field, which fastmcp 3.4.7's test
      # compares against an exact list without it. fastmcp's main branch
      # already expects the field.
      # On macOS, a test in anthropic, which fastmcp's tests need, gets a
      # timeout where it expects a refused connection. Linux has it cached,
      # so it's left alone there.
      # Both are overridden for mcp-nixos alone, which Claude Code runs and
      # is their only user here.
      overlay = _final: prev: {
        mcp-nixos = prev.mcp-nixos.override {
          python3Packages = prev.python3Packages.overrideScope (
            _pyFinal: pyPrev:
            {
              fastmcp = pyPrev.fastmcp.overridePythonAttrs (old: {
                disabledTests = (old.disabledTests or [ ]) ++ [ "test_storage_data_structure" ];
              });
            }
            // prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
              anthropic = pyPrev.anthropic.overridePythonAttrs (old: {
                disabledTests = (old.disabledTests or [ ]) ++ [
                  "test_aiohttp_refused_connection_is_not_a_timeout"
                ];
              });
            }
          );
        };
      };
    }
  ];
}
