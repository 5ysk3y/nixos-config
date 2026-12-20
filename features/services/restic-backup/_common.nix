# The options both platforms share for restic backups, declared under
# features.system.resticBackups.<name>. _nixos.nix runs them with systemd and
# _darwin.nix with launchd; each adds its own schedule option.
{ config, lib, ... }:
let
  cfg = config.features.system.resticBackups;
  inherit (lib) mkOption types;
in
{
  options.features.system.resticBackups = mkOption {
    default = { };
    description = "Restic backups, each with a status file that records failures.";
    type = types.attrsOf (
      types.submodule {
        options = {
          paths = mkOption { type = types.listOf types.str; };
          repository = mkOption { type = types.str; };
          passwordFile = mkOption { type = types.str; };
          environmentFile = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = ''
              A file of VAR=value lines for restic, outside the Nix store:
              RESTIC_REST_USERNAME and RESTIC_REST_PASSWORD for a rest-server
              repository, so the password isn't in the repository URL.
            '';
          };
          appendOnly = mkOption {
            type = types.bool;
            default = false;
            description = ''
              The repository is on a rest-server in --append-only mode, which
              refuses every delete except of locks. Retention then runs on the
              server, so the client never forgets or prunes (pruneOpts is
              ignored). Backups and checks wait up to an hour for a lock the
              server's prune holds rather than failing.
            '';
          };
          extraOptions = mkOption {
            type = types.listOf types.str;
            default = [ ];
          };
          extraBackupArgs = mkOption {
            type = types.listOf types.str;
            default = [ ];
          };
          exclude = mkOption {
            type = types.listOf types.str;
            default = [ ];
            description = "Patterns excluded from the backup, one restic exclude pattern per entry.";
          };
          inhibitsSleep = mkOption {
            type = types.bool;
            default = false;
            description = "Block sleep while the backup runs, for hosts that sleep.";
          };
          backupPrepareCommand = mkOption {
            type = types.nullOr types.lines;
            default = null;
            description = ''
              Runs before the backup. On darwin, exiting with 75 skips this
              run without counting it as a failure, for a laptop that's away
              from the backup server.
            '';
          };
          pruneOpts = mkOption {
            description = "Options for `restic forget --prune` after each backup. Ignored when appendOnly is set.";
            type = types.listOf types.str;
            default = [
              "--keep-daily 7"
              "--keep-weekly 4"
              "--keep-monthly 6"
            ];
          };
          checkOpts = mkOption {
            type = types.listOf types.str;
            default = [ "--read-data-subset=2G" ];
            description = ''
              Options for the `restic check` run after every backup and prune.
              A failed check fails the backup, so it's recorded in the status
              file like any other failure. The default re-reads a random 2G of
              the repository's data each run: a fixed amount, so the check
              doesn't grow with the repository, while every pack is still read
              over time. [ ] disables the check.
            '';
          };
          statusFile = mkOption {
            type = types.str;
            default = "/var/log/restic_backup_local.log";
            description = ''
              Where this backup's status is recorded: empty after a success,
              "local failure" after a failure. Zabbix watches it on Linux.
            '';
          };
          notifyUser = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = ''
              A user to send a desktop notification to when this backup
              fails. Skipped when they have no session running; it never
              affects the backup or the status file.
            '';
          };
        };
      }
    );
  };

  config.assertions = lib.mkIf (cfg != { }) [
    {
      assertion = lib.allUnique (lib.mapAttrsToList (_: b: b.statusFile) cfg);
      message = "features.system.resticBackups: each backup needs its own statusFile, or they overwrite each other's status.";
    }
  ];
}
