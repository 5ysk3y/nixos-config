# Single source of truth for macbook's overlays and their audit metadata.
# See hosts/personal/gibson/overlays/overlay-entries.nix for the full convention
# explanation (exempt vs meta, final vs prev discipline).
{ inputs, ... }:
{
  permanent = final: prev: {
    qutebrowser = prev.qutebrowser.overrideAttrs (old: {
      # nixpkgs starts qutebrowser through a wrapper that runs its entry point
      # as a Python script, so the process's arguments are
      # `python .qutebrowser-wrapped ...`. macOS hands any plain argument to
      # the app as a file to open, and qutebrowser opened that script in a
      # tab on every launch. The first patch skips it.
      #
      # A link macOS hands the running qutebrowser opens as a tab, but
      # qutebrowser leaves its window where it is on purpose. macOS has
      # already made the app active, so you end up with no window in front,
      # and none when the window is full screen in another Space. The second
      # patch raises the window, as a link from another qutebrowser does.
      # Neither has an upstream report to track.
      patches = (old.patches or [ ]) ++ [
        ./patches/qutebrowser-skip-entry-script.patch
        ./patches/qutebrowser-raise-on-open-url.patch
      ];

      # nixpkgs builds the app bundle from the Linux .desktop file, and its
      # Info.plist doesn't say the app opens web links. macOS then never
      # offers it as a browser, so it can't be made the default. This adds
      # the http/https URL types and HTML document types that qutebrowser's
      # own macOS build declares. postFixup runs after the bundle is made.
      postFixup = (old.postFixup or "") + ''
        ${final.buildPackages.python3.interpreter} - "$out/Applications/qutebrowser.app/Contents/Info.plist" <<'EOF'
        import plistlib, sys
        path = sys.argv[1]
        with open(path, "rb") as f:
            info = plistlib.load(f)
        info["CFBundleURLTypes"] = [
            {"CFBundleURLName": "Web site URL", "CFBundleURLSchemes": ["http", "https"]},
        ]
        info["CFBundleDocumentTypes"] = [
            {
                "CFBundleTypeName": "HTML document",
                "CFBundleTypeRole": "Viewer",
                "LSItemContentTypes": ["public.html", "public.xhtml"],
            },
        ]
        with open(path, "wb") as f:
            plistlib.dump(info, f)
        EOF
      '';
    });
  };
  tracked = [
    {
      id = "linux-builder-vz";
      meta = {
        strategy = "nixpkgs-version";
        description = "Takes the linux-builder VM from an older nixpkgs whose VM image cache.nixos.org has";
        # The builder VM's kernel. A kernel bump changes the VM's initrd,
        # and that's when the builder goes uncached.
        attr = "darwin.linux-builder-vz.nixosConfig.boot.kernelPackages.kernel.version";
        threshold = "6.18.66";
        evalAttr = "darwin.linux-builder-vz";
        systems = [ "aarch64-darwin" ];
        notes = "Remove together with the nixpkgs-linux-builder input in flake.nix. If the builder is still uncached when this retires, the darwin full build fails again: re-pin the input to a rev whose builder is cached and raise the threshold.";
      };
      # The VM's initrd and NixOS system are aarch64-linux derivations. Hydra
      # has none cached for darwin.linux-builder-vz at the locked nixpkgs
      # (its builds failed on a dependency from 21 to 24 Nov), and the darwin
      # full build can't build them. nixos-unstable doesn't gate on any darwin
      # job, so the channel moved on regardless. The pinned rev's builder is
      # cached. nix-darwin's cores/memory overrides don't change those paths.
      overlay = _final: prev: {
        darwin = prev.darwin.overrideScope (
          _: _: {
            inherit (inputs.nixpkgs-linux-builder.legacyPackages.${prev.stdenv.hostPlatform.system}.darwin)
              linux-builder-vz
              ;
          }
        );
      };
    }
  ];
}
