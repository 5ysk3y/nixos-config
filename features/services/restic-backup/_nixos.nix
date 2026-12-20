# Restic backups on NixOS, run by services.restic and checked after every
# run, that also record failures in a status file for Zabbix to monitor.
# Import by name (inputs.self.modules.nixos.restic-backup) and declare each
# backup under features.system.resticBackups.<name> (options in _common.nix).
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.features.system.resticBackups;
  inherit (lib) mkOption types;

  # Run as the user, against their session bus. Waits briefly for a
  # notification daemon rather than letting notify-send start one outside
  # the desktop session.
  notifyFailure = pkgs.writeShellScript "restic-notify-failure" ''
    ${pkgs.glib}/bin/gdbus wait --session --timeout 10 org.freedesktop.Notifications >/dev/null 2>&1 &&
      ${pkgs.libnotify}/bin/notify-send --app-name=restic --urgency=critical "$1" "$2"
  '';
in
{
  imports = [ ./_common.nix ];

  # systemd's schedule, on top of the shared options
  options.features.system.resticBackups = mkOption {
    type = types.attrsOf (
      types.submodule {
        options.timerConfig = mkOption {
          type = types.attrsOf types.anything;
          # Replaces services.restic's default wholesale, so Persistent has
          # to be restated or a run missed while the host was down never
          # happens.
          default = {
            OnCalendar = "2:30";
            Persistent = true;
          };
        };
      }
    );
  };

  config = lib.mkIf (cfg != { }) {
    services.restic.backups = lib.mapAttrs (
      _: b:
      let
        # restic's global --retry-lock (0.16+) waits for a lock rather than
        # failing; here, the server's nightly prune.
        retryLock = lib.optional b.appendOnly "--retry-lock 1h";
      in
      {
        inherit (b)
          paths
          repository
          passwordFile
          environmentFile
          extraOptions
          exclude
          inhibitsSleep
          timerConfig
          ;
        pruneOpts = if b.appendOnly then [ ] else b.pruneOpts;
        extraBackupArgs = b.extraBackupArgs ++ retryLock;
        # services.restic puts these straight into ExecStart, where systemd
        # reads "%" as a specifier; "%%" is how a literal "%" gets through.
        checkOpts =
          map (lib.replaceStrings [ "%" ] [ "%%" ]) b.checkOpts
          ++ lib.optionals (b.checkOpts != [ ]) retryLock;
        # Empty the status file before the backup's own prepare step, so
        # each run's status starts clean. If that step fails, onFailure
        # still writes "local failure" over it.
        backupPrepareCommand =
          ": > ${b.statusFile}"
          + lib.optionalString (b.backupPrepareCommand != null) ("\n" + b.backupPrepareCommand);
      }
    ) cfg;

    systemd = {
      tmpfiles.rules = lib.mapAttrsToList (_: b: "f ${b.statusFile} 0644 root root -") cfg;
      services = lib.concatMapAttrs (name: b: {
        "restic-backups-${name}" = {
          onFailure = [
            "restic-backup-failure-${name}.service"
          ];
          # Lowest CPU and disk priority, so a run that starts at boot or on
          # resume (Persistent) stays out of the way of whoever is using the
          # host. The prepare step runs at the same priority.
          serviceConfig = {
            Nice = 19;
            IOSchedulingClass = "idle";
          };
          # A run that fell due during sleep starts on resume, while logind
          # still refuses sleep inhibitors ("The operation inhibition has
          # been requested for is already running"), so systemd-inhibit fails
          # the run before restic starts. Waiting for the sleep job to finish
          # first lets the inhibitor through.
          after = lib.optionals b.inhibitsSleep inputs.self.lib.sleepTargets;
        };
        "restic-backup-failure-${name}" = {
          description = "Records restic backup failure for Zabbix monitoring (${name})";
          serviceConfig.Type = "oneshot";
          script = ''
            echo "local failure" > ${b.statusFile}
          ''
          + lib.optionalString (b.notifyUser != null) ''
            bus="/run/user/$(id -u ${b.notifyUser})/bus"
            if [ -S "$bus" ]; then
              ${pkgs.util-linux}/bin/runuser -u ${b.notifyUser} -- \
                env DBUS_SESSION_BUS_ADDRESS="unix:path=$bus" ${notifyFailure} \
                "Backup failed: ${name}" "See: sudo journalctl -u restic-backups-${name}" || true
            fi
          '';
        };
      }) cfg;
    };
  };
}
