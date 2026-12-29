# Restic backups on macOS, run by launchd: the same backup, prune and check
# as _nixos.nix, with failures recorded in the status file and sent to the
# user as a notification. Import by name
# (inputs.self.modules.darwin.restic-backup) and declare each backup under
# features.system.resticBackups.<name> (options in _common.nix).
#
# A laptop is often asleep or away, so a backup doesn't run at a set time.
# launchd tries every `interval` seconds, and a try only backs up when the
# last success is older than `minInterval`, the battery isn't low and the
# prepare step (for example a reachability check) doesn't skip it. On
# battery it also has to be fully awake: asleep, it can only back up while
# plugged in, which is Time Machine's rule under Power Nap too. The
# first chance each day at home is then taken, whenever it comes.
#
# macOS's privacy controls stop a background job reading ~/Desktop,
# ~/Documents, Mail, Messages and the like unless it has Full Disk Access.
# So each backup runs through restic-backup-shell (restic-backup-shell.c), a
# small program at a fixed path that starts Apple's /bin/bash as a child;
# that program is what gets Full Disk Access (once, by hand), and bash,
# restic and everything else it starts inherit the access from it. It
# can't be a copy of /bin/bash: launch constraints stop Apple's binaries
# running from anywhere but where macOS installed them.
#
# Full Disk Access doesn't cover everything: macOS encrypts some files so that
# nothing, root included, can open them while the screen is locked. A run
# then still saves its snapshot, but restic exits 3. When every unreadable
# file is one of those (restic-locked-files.c checks each one), the run is
# deferred rather than failed: later tries back up again as soon as the files
# open, which is the first try after an unlock. Any other unreadable file
# fails the run at once, as does going `completeWithin` without a complete
# backup.
#
# A grant holds only while the program's code is unchanged, and a rebuild
# with a newer compiler changes it. So activation replaces the installed
# copy only when the program's source changes, never on a Nix update.
# Only root can run it: otherwise any program could start it with its own
# commands and borrow that access.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.features.system.resticBackups;
  inherit (lib) mkOption types;

  # Grant Full Disk Access to this path
  shell = "/usr/local/libexec/restic-backup-shell";
  shellSource = ./restic-backup-shell.c;
  shellProgram = pkgs.runCommandCC "restic-backup-shell" { } ''
    mkdir -p $out/bin
    $CC -O2 -Wall -o $out/bin/restic-backup-shell ${shellSource}
  '';
  # Changes only when the source does, so a new compiler doesn't replace the
  # installed copy and lose its grant
  shellVersion = builtins.hashFile "sha256" shellSource;

  # Kept apart from the launcher, whose code can't change without losing its
  # grant
  lockedFiles =
    pkgs.runCommandCC "restic-locked-files" { meta.mainProgram = "restic-locked-files"; }
      ''
        mkdir -p $out/bin
        $CC -O2 -Wall -o $out/bin/restic-locked-files ${./restic-locked-files.c}
      '';

  # The CA bundle nix-darwin builds from security.pki, which includes the
  # home CA (features/core/system/security). restic on macOS otherwise checks
  # certificates only against the system keychain.
  caBundle = "/etc/ssl/certs/ca-certificates.crt";

  restic = lib.getExe pkgs.restic;

  logFile = name: "/var/log/restic-backup-${name}.log";
  # Touched after each successful run; its age decides whether a try backs up
  stampFile = name: "/var/db/restic-backup-${name}.last-success";
  # The files the last run found locked, while a complete backup is still owed
  deferredFile = name: "/var/db/restic-backup-${name}.deferred";
  # Touched when a failure notification is sent
  notifiedFile = name: "/var/db/restic-backup-${name}.last-notified";

  resticCmd = b: lib.concatStringsSep " " ([ restic ] ++ b.extraOptions);

  # The repository, password, CA and cache, shared by the job and the
  # restic-<name> command so both use the same cache
  resticEnv = b: ''
    export RESTIC_REPOSITORY=${lib.escapeShellArg b.repository}
    export RESTIC_PASSWORD_FILE=${lib.escapeShellArg b.passwordFile}
    export RESTIC_CACERT=${caBundle}
    export RESTIC_CACHE_DIR=/var/root/Library/Caches/restic
    ${lib.optionalString (b.environmentFile != null) ''
      set -a
      . ${lib.escapeShellArg b.environmentFile} || fail "can't read ${b.environmentFile}"
      set +a
    ''}
  '';

  # restic-<name>: restic set up for this backup's repository, for browsing
  # snapshots and restores. Runs itself again with sudo, since the secrets
  # are root's. Run from a terminal, it has that terminal's access, not the
  # backup job's Full Disk Access.
  wrapper =
    name: b:
    pkgs.writeShellScriptBin "restic-${name}" ''
      [ "$(/usr/bin/id -u)" -eq 0 ] || exec /usr/bin/sudo "$0" "$@"
      fail() {
        echo "$1" >&2
        exit 1
      }
      ${resticEnv b}
      exec ${resticCmd b} "$@"
    '';

  script =
    name: b:
    let
      # restic's global --retry-lock waits for a lock rather than failing;
      # here, the server's nightly prune.
      retryLock = lib.optional b.appendOnly "--retry-lock 1h";
      resticCmd' = resticCmd b;
      # Option lists are joined with spaces, unquoted, as services.restic
      # does on NixOS: an entry like "--retry-lock 1h" is two arguments
      pathsFile = pkgs.writeText "restic-${name}-paths" (lib.concatLines b.paths);
      excludeFile = pkgs.writeText "restic-${name}-excludes" (lib.concatLines b.exclude);
      prepare = pkgs.writeShellScript "restic-${name}-prepare" b.backupPrepareCommand;
    in
    # Run by Apple's /bin/bash 3.2, through the launcher (see `shell` above)
    pkgs.writeText "restic-backup-${name}" ''
      set -u

      # Not due yet: a recent run succeeded. Quiet, as this is most tries.
      now=$(/bin/date +%s)
      last=$(/usr/bin/stat -f %m ${stampFile name} 2>/dev/null || echo 0)
      [ $((now - last)) -ge ${toString b.minInterval} ] || exit 0

      # The last run found files locked with the screen. Until they open, only
      # back up again once that snapshot is as old as a normal backup would be.
      deferred=$(/usr/bin/stat -f %m ${deferredFile name} 2>/dev/null || echo 0)
      if [ $((now - deferred)) -lt ${toString b.minInterval} ]; then
        while IFS= read -r file; do
          [ ! -e "$file" ] || : 2>/dev/null <"$file" || exit 0
        done <${deferredFile name}
      fi

      # On battery and below the threshold: wait for a better time
      if /usr/bin/pmset -g batt | /usr/bin/grep -q "'Battery Power'"; then
        level=$(/usr/bin/pmset -g batt | /usr/bin/grep -o '[0-9][0-9]*%' | /usr/bin/head -n 1 | /usr/bin/tr -d %)
        if [ -n "$level" ] && [ "$level" -lt ${toString b.minBatteryPercent} ]; then
          echo "$(/bin/date '+%F %T') battery at $level%; skipping"
          exit 0
        fi
        # A dark wake, where the Mac wakes for a few seconds with its display
        # off, has no graphics. On battery macOS ends it regardless of
        # caffeinate, which would cut a backup off. (`pmset disablesleep` would
        # hold it, but also with the lid shut in a bag.) Quiet, as there are
        # several an hour.
        /usr/bin/pmset -g systemstate | /usr/bin/grep -q Graphics || exit 0
      fi

      # fail <message> [<notification title>]
      fail() {
        echo "$1" >&2
        echo "local failure" > ${b.statusFile}
        ${lib.optionalString (b.notifyUser != null) ''
          # A failing backup is retried every try: notify once per
          # minInterval, not every time
          notified=$(/usr/bin/stat -f %m ${notifiedFile name} 2>/dev/null || echo 0)
          if [ $(($(/bin/date +%s) - notified)) -ge ${toString b.minInterval} ]; then
            /usr/bin/touch ${notifiedFile name}
            title=''${2:-"Backup failed: ${name}"}
            uid=$(/usr/bin/id -u ${b.notifyUser} 2>/dev/null) &&
              /bin/launchctl asuser "$uid" /usr/bin/sudo -u ${b.notifyUser} \
                /usr/bin/osascript -e "display notification \"See ${logFile name}\" with title \"$title\"" \
                || true
          fi
        ''}
        exit 1
      }

      echo "== $(/bin/date '+%F %T') starting"

      # Keeps the Mac awake until this script exits: -i while it's fully awake,
      # and -s in a dark wake, which macOS only honours on mains power
      ${lib.optionalString b.inhibitsSleep "/usr/bin/caffeinate -i -s -w $$ &"}

      ${resticEnv b}

      ${lib.optionalString (b.backupPrepareCommand != null) ''
        ${prepare}
        rc=$?
        if [ "$rc" -eq 75 ]; then
          echo "skipped by the prepare step"
          exit 0
        elif [ "$rc" -ne 0 ]; then
          fail "prepare step failed ($rc)"
        fi
      ''}

      : > ${b.statusFile}

      # Exit code 3: the snapshot was saved, but some files couldn't be read
      # or a backup path was missing. Prune and check still run, then the
      # run is recorded as deferred or as a failure.
      errors=$(/usr/bin/mktemp -t restic-backup) || fail "can't create a temporary file"
      trap '/bin/rm -f "$errors"' EXIT
      # Any earlier deferral ends here; this run decides afresh
      /bin/rm -f ${deferredFile name}
      ${resticCmd'} backup \
        ${lib.concatStringsSep " " (b.extraBackupArgs ++ retryLock)} \
        --files-from ${pathsFile} --exclude-file ${excludeFile} \
        2>"$errors"
      rc=$?
      /bin/cat "$errors" >&2
      incomplete=
      if [ "$rc" -eq 3 ]; then
        incomplete=1
      elif [ "$rc" -ne 0 ]; then
        fail "backup failed ($rc)"
      fi

      ${lib.optionalString (!b.appendOnly && b.pruneOpts != [ ]) ''
        ${resticCmd'} forget --prune ${lib.concatStringsSep " " b.pruneOpts} \
          || fail "forget/prune failed ($?)"
      ''}

      ${lib.optionalString (b.checkOpts != [ ]) ''
        ${resticCmd'} check ${lib.concatStringsSep " " (b.checkOpts ++ retryLock)} \
          || fail "check failed ($?)"
      ''}

      # Deferred only if every error is a refused open or read of a file that
      # locks with the screen, and no backup path was missing
      if [ -n "$incomplete" ] &&
        ! /usr/bin/grep -q ' does not exist, skipping$' "$errors" &&
        ! /usr/bin/grep '^error: ' "$errors" |
          /usr/bin/grep -Eqv '^error: (open|read) /.*: operation not permitted$'; then
        locked=$(/usr/bin/sed -En 's/^error: (open|read) (.*): operation not permitted$/\2/p' "$errors")
        if [ -n "$locked" ] && other=$(printf '%s\n' "$locked" | ${lib.getExe lockedFiles}); then
          printf '%s\n' "$locked" >${deferredFile name}
          [ $((now - last)) -lt ${toString b.completeWithin} ] ||
            fail "no complete backup for too long: some files were locked with the screen on every run" \
              "Backup incomplete: ${name}"
          echo "== $(/bin/date '+%F %T') saved, except files locked with the screen; will finish after an unlock"
          exit 0
        fi
        echo "''${other:-}" >&2
      fi

      # Usually Full Disk Access missing from ${shell}
      [ -z "$incomplete" ] ||
        fail "backup incomplete: some files couldn't be read (see the warnings above)" \
          "Backup incomplete: ${name}"

      /usr/bin/touch ${stampFile name}
      /bin/rm -f ${notifiedFile name}
      echo "== $(/bin/date '+%F %T') done"
    '';
in
{
  imports = [ ./_common.nix ];

  # launchd's schedule, on top of the shared options
  options.features.system.resticBackups = mkOption {
    type = types.attrsOf (
      types.submodule {
        options = {
          interval = mkOption {
            type = types.ints.positive;
            default = 3600;
            description = "Seconds between tries, as launchd StartInterval.";
          };
          minInterval = mkOption {
            type = types.ints.unsigned;
            # Under a day, so the time of day can drift earlier as well as later
            default = 20 * 3600;
            description = "Seconds since the last successful backup before a try backs up again.";
          };
          completeWithin = mkOption {
            type = types.ints.positive;
            default = 7 * 24 * 3600;
            description = ''
              Seconds since the last complete backup after which a run that
              finds files locked with the screen counts as a failure.
            '';
          };
          minBatteryPercent = mkOption {
            type = types.ints.between 0 100;
            default = 30;
            description = "On battery below this level, a try is skipped.";
          };
          startCalendarInterval = mkOption {
            type = types.listOf (types.attrsOf types.int);
            default = [ ];
            example = [
              {
                Hour = 3;
                Minute = 2;
              }
            ];
            description = ''
              Extra tries at set times, as launchd StartCalendarInterval
              entries: for example just after a scheduled wake. launchd runs
              one missed during sleep once on wake.
            '';
          };
        };
      }
    );
  };

  config = lib.mkIf (cfg != { }) {
    launchd.daemons = lib.mapAttrs' (
      name: b:
      lib.nameValuePair "restic-backup-${name}" {
        serviceConfig = {
          # Started by the launcher directly, not through a Nix shell, so the
          # launcher is the process macOS checks for Full Disk Access
          ProgramArguments = [
            shell
            "${script name b}"
          ];
          StartInterval = b.interval;
          # Runs on the efficiency cores with throttled disk access, so a run
          # that starts while the Mac is in use stays out of the way
          ProcessType = "Background";
          LowPriorityIO = true;
          StandardOutPath = logFile name;
          StandardErrorPath = logFile name;
        }
        // lib.optionalAttrs (b.startCalendarInterval != [ ]) {
          StartCalendarInterval = b.startCalendarInterval;
        };
      }
    ) cfg;

    environment.systemPackages = lib.mapAttrsToList wrapper cfg;

    # The launcher, installed when missing or when its source has changed.
    # A replaced copy needs its Full Disk Access grant again.
    system.activationScripts.extraActivation.text = lib.mkAfter ''
      /bin/mkdir -p ${dirOf shell}
      if [ ! -f ${shell} ] || [ "$(/bin/cat ${shell}.version 2>/dev/null)" != ${shellVersion} ]; then
        /usr/bin/install -o root -g wheel -m 0700 ${shellProgram}/bin/restic-backup-shell ${shell}
        echo ${shellVersion} > ${shell}.version
        echo "restic-backup-shell installed: grant ${shell} Full Disk Access" >&2
      fi
      /usr/sbin/chown root:wheel ${shell}
      /bin/chmod 0700 ${shell}
      ${lib.concatMapStringsSep "\n" (b: "/usr/bin/touch ${b.statusFile}") (lib.attrValues cfg)}
    '';

    # launchd appends to the logs and nothing trims them. Rotated by size:
    # N because there's no PID file to signal; each run opens the log anew.
    system.newsyslog = {
      enable = true;
      files.restic-backup = lib.mapAttrsToList (name: _: {
        logfilename = logFile name;
        size = "1024";
        count = 3;
        flags = [
          "Z"
          "N"
        ];
      }) cfg;
    };
  };
}
