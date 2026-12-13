# The gaming feature's overlay. See
# hosts/personal/gibson/overlays/overlay-entries.nix for the convention.
# Applied and audited from ./default.nix (infraLib.overlaysModule and
# infra.sharedOverlayEntries).
_: {
  # Heroic keeps the display awake for as long as anything it launched is
  # running, launchers such as Battle.net included, and has no setting to
  # turn that off. Hyprland keeps the screen on for a fullscreen game
  # instead (the game rule in gibson's hyprland-host.lua), so both of
  # Heroic's display-sleep calls are taken out.
  # A game that is launching or playing also takes Heroic's suspend block,
  # which is held until the game exits. Under Wayland, Electron holds that
  # block as an idle inhibitor, so it stops the screen idling too. Taking
  # launching and playing out of the frontend's list of pending operations
  # keeps the block to installs, updates and other downloads.
  # substituteInPlace --replace-fail fails the build if an update changes
  # any of these, so a Heroic release that reworks them is noticed rather
  # than patched wrongly. The stop check is loosened so it skips the
  # never-started ID. Heroic 3 checks for that itself, so that one
  # replacement is allowed to find nothing.
  permanent = _final: prev: {
    heroic-unwrapped = prev.heroic-unwrapped.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        substituteInPlace src/backend/main.ts \
          --replace-fail \
            "displaySleepId = powerSaveBlocker.start('prevent-display-sleep')" \
            "// display sleep block removed by nixos-config"
        substituteInPlace src/backend/launcher.ts \
          --replace-fail \
            "powerDisplayId = powerSaveBlocker.start('prevent-display-sleep')" \
            "// display sleep block removed by nixos-config" \
          --replace-quiet \
            "if (powerDisplayId !== null) {" \
            "if (powerDisplayId != null) {"
        substituteInPlace src/frontend/state/GlobalState.tsx \
          --replace-fail $'\'launching\',\n      \'playing\',\n      ' ""
      '';
    });
  };

  tracked = [ ];
}
