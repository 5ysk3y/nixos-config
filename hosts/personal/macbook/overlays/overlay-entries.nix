# Single source of truth for macbook's overlays and their audit metadata.
# See hosts/personal/gibson/overlays/overlay-entries.nix for the full convention
# explanation (exempt vs meta, final vs prev discipline).
{ inputs }:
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
      #
      # After a switch, macOS starts the new build for a link while the old
      # one still runs. That second qutebrowser gets the link as a FileOpen
      # event only once its event loop runs, but it has already sent the
      # running one an empty command, which opens a new window, and quit.
      # The third patch waits briefly for that event and passes the link on.
      # None of them has an upstream report to track.
      patches = (old.patches or [ ]) ++ [
        ./patches/qutebrowser-skip-entry-script.patch
        ./patches/qutebrowser-raise-on-open-url.patch
        ./patches/qutebrowser-forward-launch-url.patch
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
      id = "qtwebengine";
      meta = {
        # The failure has no upstream issue to track, so it goes by version
        strategy = "nixpkgs-version";
        attr = "qt6Packages.qtwebengine.version";
        threshold = "6.140.2";
        evalAttr = "qutebrowser";
        description = "Keeps qutebrowser and syncthingtray on QtWebEngine 6.140.0, as 6.140.1 fails on Hydra for macOS and isn't cached";
        systems = [ "aarch64-darwin" ];
        notes = "Coupled removal: also remove the nixpkgs-qtwebengine flake input. First check that cache.nixos.org has the locked QtWebEngine for aarch64-darwin, and raise the threshold if it doesn't. If 6.140.1 gets cached before then, this can go early.";
      };
      # Building QtWebEngine here or in CI takes hours. Qt and Python come
      # from one nixpkgs on purpose, so qutebrowser doesn't mix Qt versions.
      # It replaces the python3 set by the shared qutebrowser-pykeepass
      # entry, which this older nixpkgs doesn't need. syncthingtray is the
      # same version in both, so it's taken from the older one as cached.
      overlay =
        _final: prev:
        let
          pinned = import inputs.nixpkgs-qtwebengine {
            inherit (prev.stdenv.hostPlatform) system;
            inherit (prev) config;
          };
        in
        {
          qutebrowser = prev.qutebrowser.override {
            inherit (pinned) python3 qt6Packages;
          };
          inherit (pinned) syncthingtray;
        };
    }
    {
      id = "restic";
      meta = {
        strategy = "nixpkgs-issue";
        description = "Skips the com.apple.data-container-personality xattr when backing up, which made the ~/Library/Containers tree blob over 500 MB";
        evalAttr = "restic";
        systems = [ "aarch64-darwin" ];
        trackingIssues = [
          {
            repo = "restic/restic";
            number = 3643;
          }
        ];
        notes = "Upstream plans to store large xattrs as data blobs; check that a fixed release stores them that way before dropping this";
      };
      # macOS puts a 3-5 MB plist in this attribute on every folder in
      # ~/Library/Containers. restic stores attributes inside the
      # directory's tree blob, which is never split, so the Containers tree
      # reached 513 MiB. Reading or copying it needs several times that in
      # memory at once, which backupServer's offsite copy can't spare, and
      # each day a container changes adds another one. The attribute isn't
      # backed up or restored; macOS writes it when it sets up a container.
      # Only the macbook's restic is patched.
      overlay = _final: prev: {
        restic = prev.restic.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [ ./patches/restic-skip-container-personality.patch ];
        });
      };
    }
  ];
}
