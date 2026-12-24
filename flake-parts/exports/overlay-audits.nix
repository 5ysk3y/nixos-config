{
  lib,
  config,
  inputs,
  ...
}:
let
  inherit (config.infra) hosts;

  # Checks each strategy's required fields at eval time, so a malformed
  # entry fails `nix eval .#overlayAudits` with a message saying what's
  # missing, rather than producing a bad audit in CI.
  # `entry` is the meta exactly as written, before the option defaults below
  # fill it in, so a missing field reads as `or` its default here.
  validateEntry =
    hostKey: id: entry:
    let
      inherit (entry) strategy;
      loc = "${hostKey} / ${id}";

      assertVersionFields = lib.assertMsg (
        (entry.threshold or null) != null
      ) "overlayAudits: ${loc} uses nixpkgs-version but is missing required field 'threshold'";

      assertIssueFields = lib.assertMsg (
        (entry.trackingIssues or [ ]) != [ ]
      ) "overlayAudits: ${loc} uses nixpkgs-issue but 'trackingIssues' is empty";

      assertPRFields = lib.assertMsg (
        (entry.trackingPRs or [ ]) != [ ]
      ) "overlayAudits: ${loc} uses nixpkgs-pr but 'trackingPRs' is empty";

      valid =
        if strategy == "nixpkgs-version" then
          assertVersionFields
        else if strategy == "nixpkgs-issue" then
          assertIssueFields
        else if strategy == "nixpkgs-pr" then
          assertPRFields
        else
          true;
    in
    assert valid;
    entry;

  # Every entry in an overlay-entries.nix `tracked` list must declare either
  # `exempt = true` (a deliberate opt-out) or `meta` (audit metadata). An
  # entry with neither would still apply its override, but would be missing
  # from flake.overlayAudits, so neither the liveness check nor CI would
  # ever look at it.
  validateTrackedList =
    hostKey: tracked:
    let
      checkEntry =
        e:
        lib.assertMsg ((e.exempt or false) || (e ? meta))
          "overlayAudits: ${hostKey} / ${e.id or "<unknown>"} has neither 'exempt = true' nor 'meta' — every tracked overlay entry must declare one or the other";

      # meta.trackingOnly marks a workaround that isn't an overlay, so it
      # must match whether the entry has one: an overlay left out by mistake
      # shouldn't pass as tracking-only, or skip the liveness check.
      checkOverlay =
        e:
        lib.assertMsg ((e ? overlay) != (e.meta.trackingOnly or false))
          "overlayAudits: ${hostKey} / ${e.id or "<unknown>"} must have either an 'overlay' or 'meta.trackingOnly = true', and not both";

      # `coupledTo` makes an exempt entry retire with another entry in the
      # same list (see gateTracked in flake-parts/hosts/registry.nix), so it
      # must name one that carries meta.
      metaIds = map (e: e.id) (builtins.filter (e: e ? meta) tracked);
      checkCoupling =
        e:
        !(e ? coupledTo)
        ||
          lib.assertMsg ((e.exempt or false) && lib.elem e.coupledTo metaIds)
            "overlayAudits: ${hostKey} / ${e.id or "<unknown>"} has coupledTo = \"${e.coupledTo}\", but only an exempt entry may set it, and it must name an entry with meta in the same list";
    in
    assert lib.all checkEntry tracked;
    assert lib.all checkOverlay tracked;
    assert lib.all checkCoupling tracked;
    tracked;

  # Reads one overlay-entries.nix — the same file that builds
  # nixpkgs.overlays for its host (or, for shared entries, the feature that
  # owns it), validates its `tracked` list, and returns the `meta` of each
  # entry that has one, keyed by id.
  #
  # Only `inputs` is passed: reading id, meta and exempt never forces an
  # entry's `overlay`. The overlays themselves are applied by
  # overlaysModule (flake-parts/hosts/registry.nix).
  readAudits =
    key: entriesFile:
    let
      entries = import entriesFile { inherit inputs; };
      tracked = validateTrackedList key (entries.tracked or [ ]);
      withMeta = builtins.filter (e: e ? meta) tracked;
    in
    lib.listToAttrs (
      map (e: {
        name = e.id;
        value = validateEntry key e.id e.meta;
      }) withMeta
    );

  # Per-host audits come from each host's overlayEntries file, keyed by
  # hostname so the CI script can report which host each overlay belongs
  # to. Hosts without one get an empty set.
  readHostAudits =
    hostKey: host: if host.overlayEntries != null then readAudits hostKey host.overlayEntries else { };
  hostAudits = lib.mapAttrs readHostAudits hosts;

  # Entry files that aren't a host's own overlayEntries — e.g. the
  # system-wide overlays feature, which reaches hosts via their profiles —
  # register themselves under infra.sharedOverlayEntries (keyed by audit group
  # name) and get the same treatment.
  sharedAudits = lib.mapAttrs readAudits config.infra.sharedOverlayEntries;

in
{
  options.infra.sharedOverlayEntries = lib.mkOption {
    type = lib.types.attrsOf lib.types.path;
    default = { };
    description = ''
      overlay-entries files not owned by a single host, keyed by the audit
      group name they appear under in flake.overlayAudits. Set by the
      feature that owns the file, e.g. features/core/system/overlays.
    '';
  };

  options.flake.overlayAudits = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.attrsOf (
        lib.types.submodule {
          options = {
            strategy = lib.mkOption {
              type = lib.types.enum [
                "nixpkgs-version"
                "nixpkgs-issue"
                "nixpkgs-pr"
              ];
              description = "Detection strategy for overlay obsolescence.";
            };

            trackingOnly = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = ''
                Whether the entry tracks a workaround set somewhere else, such as
                in a feature's module, rather than an overlay. It has no
                `overlay`, and the liveness check skips it. `notes` should say
                what to remove.
              '';
            };

            description = lib.mkOption {
              type = lib.types.str;
              description = "Human-readable description of what this overlay does and why.";
            };

            systems = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              description = "Systems this overlay applies to. Scopes nix eval to the correct platform.";
            };

            attr = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = ''
                nixpkgs legacyPackages attribute path for version eval (nixpkgs-version only).
                Defaults to <id>.version if unset — only specify when non-standard
                (e.g. linuxPackages.nvidiaPackages.new_feature.version).
              '';
            };

            evalAttr = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = ''
                Nix attribute path (relative to pkgs) to evaluate for the liveness
                check — i.e. does this override still evaluate against the current
                locked nixpkgs at all, independent of tracking-issue/PR/version
                status. Use a dotted path for nested/scoped overrides
                (e.g. "qt6.qtwebengine"). Defaults to the entry's own id when unset.
              '';
            };

            evalHosts = lib.mkOption {
              type = lib.types.nullOr (lib.types.listOf lib.types.str);
              default = null;
              description = ''
                Explicit list of hosts to run the liveness check against.
                Required for shared/cross-host entries (e.g. under
                features/core/system/overlays) where the entry's own grouping key
                isn't itself a host name. Defaults to just the entry's own host
                when unset and that key resolves to a real host.
              '';
            };

            threshold = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = ''
                Minimum version to consider overlay obsolete (nixpkgs-version only).
                Once the locked nixpkgs reaches it, the overlay also stops applying
                (gateTracked in flake-parts/hosts/registry.nix), so a lock bump that
                ships the fix doesn't fail on the override.
              '';
            };

            trackingIssues = lib.mkOption {
              type = lib.types.listOf (
                lib.types.submodule {
                  options = {
                    repo = lib.mkOption { type = lib.types.str; };
                    number = lib.mkOption { type = lib.types.int; };
                  };
                }
              );
              default = [ ];
              description = "GitHub issues that must ALL be closed (nixpkgs-issue only).";
            };

            trackingPRs = lib.mkOption {
              type = lib.types.listOf (
                lib.types.submodule {
                  options = {
                    repo = lib.mkOption { type = lib.types.str; };
                    numbers = lib.mkOption { type = lib.types.listOf lib.types.int; };
                  };
                }
              );
              default = [ ];
              description = "GitHub PRs that must ALL be merged, grouped by repo.";
            };

            notes = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Reviewer notes: coupled removals, related files, context.";
            };
          };
        }
      )
    );
    default = { };
    description = ''
      Audit metadata for temporary overlays, sourced directly from each
      host's overlays/overlay-entries.nix (and the system-wide
      features/core/system/overlays/_overlay-entries.nix) — the same file
      that builds nixpkgs.overlays. Every entry in that file's `tracked` list
      must declare either `exempt = true` or `meta`, enforced by an eval-time
      assertion, so a temporary override can't silently exist untracked.
      Keyed by hostname (or system path), then by overlay id. Consumed by
      the audit-overlays CI workflow and the pre-commit hook via
      `nix eval .#overlayAudits --json`.
    '';
  };

  config.flake.overlayAudits = hostAudits // sharedAudits;
}
