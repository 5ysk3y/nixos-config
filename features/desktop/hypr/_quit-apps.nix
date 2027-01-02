# Quits the desktop's apps before Hyprland at shutdown. systemd stops a whole
# login session at once, so Hyprland exits while apps are still closing.
# Jellyfin Desktop has often hung when that happens, which holds up the
# shutdown.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  quitApps = pkgs.writeShellApplication {
    name = "quit-apps";
    runtimeInputs = [
      config.programs.hyprland.package
      pkgs.coreutils
      pkgs.jq
      pkgs.systemd
    ];
    text = ''
      # A rebuild that changes or removes this service stops it too, and
      # that must not close anything
      if [ "$(systemctl is-system-running)" != stopping ]; then
        echo "not shutting down, leaving apps open"
        exit 0
      fi

      XDG_RUNTIME_DIR=/run/user/$(id -u)
      export XDG_RUNTIME_DIR

      mapfile -t pids < <(
        timeout 2 hyprctl -i 0 -j clients | jq -r '[.[].pid | select(. > 0)] | unique[]'
      )
      [ "''${#pids[@]}" -gt 0 ] || exit 0
      echo "asking ''${#pids[@]} apps to quit"
      kill -TERM "''${pids[@]}" 2>/dev/null || true

      # Up to 10 seconds, then the session stops as usual with whatever is left
      for _ in $(seq 100); do
        left=()
        for pid in "''${pids[@]}"; do
          if kill -0 "$pid" 2>/dev/null; then left+=("$pid"); fi
        done
        [ "''${#left[@]}" -gt 0 ] || exit 0
        sleep 0.1
      done
      for pid in "''${left[@]}"; do
        echo "still running: $(cat "/proc/$pid/comm" 2>/dev/null || echo "$pid")"
      done
    '';
  };
in
{
  systemd = {
    services.quit-apps = {
      description = "Quit desktop apps before Hyprland at shutdown";
      wantedBy = [ "multi-user.target" ];
      # Units stop in the reverse of the order they start in, so this stops
      # before SDDM, and through the drop-in below, before login sessions
      after = [ "display-manager.service" ];
      restartIfChanged = false;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = config.infra.host.username;
        ExecStop = lib.getExe quitApps;
        TimeoutStopSec = 15;
      };
    };

    # logind creates each login's session-<n>.scope as it starts, so this is a
    # drop-in for all of them. The timeout is for anything that still hangs,
    # as systemd's default is 90 seconds.
    units."session-.scope" = {
      overrideStrategy = "asDropin";
      text = ''
        [Unit]
        Before=quit-apps.service

        [Scope]
        TimeoutStopSec=15s
      '';
    };
  };
}
