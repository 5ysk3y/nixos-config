# Single source of truth for gibson's overlays and their audit metadata.
#
# Every entry in `tracked` must be either:
#   - exempt = true   — a conscious, visible opt-out (coupled/diagnostic,
#                        no independent tracking; matches the old inline
#                        "# audit-exempt" comment convention)
#   - meta = { ... }   — real audit metadata, consumed by
#                        flake-parts/exports/overlay-audits.nix and checked
#                        by both the pre-commit hook and the weekly CI audit
#
# A `nixpkgs-version` entry stops applying by itself once the locked nixpkgs
# reaches its threshold, and warns until it's removed. That way the weekly
# flake.lock bump that ships the fix doesn't fail on the override. An exempt
# entry that only exists to support one of these sets
# `coupledTo = "<that entry's id>"` to stop applying with it.
#
# There is no third way for an entry to exist here without going through one
# of those two paths — this file *is* what builds nixpkgs.overlays, so an
# omitted exempt/meta isn't a missed check, it structurally has nowhere to go.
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
      id = "discord";
      meta = {
        strategy = "nixpkgs-pr";
        description = "Backports the fix for Discord failing to launch with its new updater";
        evalAttr = "discord";
        systems = [ "x86_64-linux" ];
        trackingPRs = [
          {
            repo = "NixOS/nixpkgs";
            numbers = [ 596428 ];
          }
        ];
        notes = "The fix only changes the Linux package, so macbook doesn't need it. The override steps aside with a warning once the locked nixpkgs carries the fix.";
      };
      # Discord's new updater ignores the wrapper's old way of turning off
      # updates and staging modules, so the app won't start. The fix drops
      # those wrapper lines and writes the same settings into the app's
      # build_info.json instead.
      # Applied to the inner package that discord's FHS environment runs,
      # and handed back through its unwrappedDiscord argument.
      overlay = _final: prev: {
        discord = prev.discord.override {
          unwrappedDiscord = prev.discord.unwrappedDiscord.overrideAttrs (
            old:
            let
              inherit (prev) lib;
              alreadyFixed = lib.hasInfix "disableUpdater" (old.postInstall or "");
              # The wrapper lines the fix removes. Dropping the last one also
              # drops `--add-flags ''`, which only passed the empty
              # commandLineArgs.
              removed = [
                "disable-breaking-updates"
                "stage-modules "
                "[ -t 1 ] || exec"
                "--add-flags ''"
              ];
              keep = line: !(lib.any (s: lib.hasInfix s line) removed);
            in
            if alreadyFixed then
              lib.warn "overlay discord: nixpkgs already has the updater fix, so it no longer applies; remove it"
                { }
            else
              {
                nativeBuildInputs = old.nativeBuildInputs ++ [ prev.jq ];
                installPhase = lib.concatStringsSep "\n" (
                  builtins.filter keep (lib.splitString "\n" old.installPhase)
                );
                postInstall = ''
                  for app in $out/opt/*/; do
                    jq --arg root "''${app}modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
                      "$app/resources/build_info.json" > build_info.json
                    install -m444 build_info.json "$app/resources/build_info.json"
                  done
                ''
                + (old.postInstall or "");
              }
          );
        };
      };
    }
  ];
}
