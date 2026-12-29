# Restic backup of the macbook's home folder, to the same rest-server as
# gibson.
#
# Everything under the home folder is backed up unless `exclude` matches it,
# so data a new app writes is covered without editing this file. Exclusions
# are limited to things that are rebuilt, re-downloaded, cached or backed up
# elsewhere, plus the sops key (restored from a YubiKey instead).
#
# iCloud Drive is backed up too, since a deletion there syncs to every
# device, but only the files already on this Mac: --exclude-cloud-files
# skips the ones stored only in iCloud, without downloading them. Messages
# and Mail are kept for the same reason. The Photos library isn't: with
# Optimise Mac Storage it holds previews, and iCloud holds the originals.
#
# The backup needs Full Disk Access to read Messages, Mail, ~/Documents and
# the like: see features/services/restic-backup/_darwin.nix.
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  home = config.infra.host.homeDirectory;
  appSupport = "${home}/Library/Application Support";
  backupHost = "backupServer.home.arpa";
  # rest-server's TLS port. Its certificate is signed by the home CA, which
  # every host trusts (features/core/system/security).
  backupPort = "8000";
in
{
  imports = [ inputs.self.modules.darwin.restic-backup ];

  sops.secrets = {
    restic-password = {
      format = "binary";
      sopsFile = "${config.infra.host.secretsPath}/secrets/macbook/restic.password";
    };

    # RESTIC_REST_USERNAME=macbook and RESTIC_REST_PASSWORD=<its htpasswd
    # password>, one per line
    restic-rest-credentials = {
      format = "binary";
      sopsFile = "${config.infra.host.secretsPath}/secrets/macbook/restic-rest-credentials";
    };
  };

  # Wake the Mac at 03:00 each night, so a backup can run while it isn't in
  # use; the extra try below is two minutes later. That only works while it's
  # plugged in, as macOS won't stay awake for it on battery. A trial: if the
  # overnight backups don't happen, remove this and the startCalendarInterval
  # entry.
  # `pmset repeat` replaces any other repeating power schedule.
  system.activationScripts.postActivation.text = lib.mkAfter ''
    /usr/bin/pmset repeat wake MTWRFSU 03:00:00
  '';

  features.system.resticBackups.macbook = {
    # Append-only: the macbook can add snapshots but never delete them.
    # Retention runs on backupServer.
    repository = "rest:https://${backupHost}:${backupPort}/macbook/";
    appendOnly = true;
    environmentFile = config.sops.secrets.restic-rest-credentials.path;
    passwordFile = config.sops.secrets.restic-password.path;
    statusFile = "/var/log/restic_backup_macbook.status";
    notifyUser = config.infra.host.username;
    # Idle sleep waits for a run to finish
    inhibitsSleep = true;

    # Every 15 minutes, so a short session at the Mac is still long enough to
    # finish a backup that found files locked with the screen. A try with
    # nothing to do quits straight away.
    interval = 900;

    startCalendarInterval = [
      {
        Hour = 3;
        Minute = 2;
      }
    ];

    # Metadata only. The data is re-read on backupServer and in S3, and a
    # daily 2G download over Wi-Fi would be the heaviest part of each run.
    checkOpts = [ "--with-cache" ];

    # Away from home the server can't be reached: skip the try (exit 75)
    # rather than fail and notify. Waits a while first, since a try that
    # starts on wake can come before the network is back.
    backupPrepareCommand = ''
      for _ in $(seq 40); do
        ${pkgs.coreutils}/bin/timeout 2 ${lib.getExe pkgs.bash} -c '</dev/tcp/${backupHost}/${backupPort}' 2>/dev/null && exit 0
        sleep 1
      done
      echo "backup server ${backupHost} unreachable; skipping" >&2
      exit 75
    '';

    extraBackupArgs = [
      "--one-file-system"
      "--exclude-caches"
      "--exclude-cloud-files"
      "--tag"
      "nix"
    ];

    paths = [ home ];

    exclude = [
      # Caches, logs and the bin
      "${home}/.Trash"
      "${home}/.cache"
      "${home}/Library/Caches"
      "${home}/Library/Group Containers/*/Caches"
      "${home}/Library/Logs"
      "${home}/Library/Containers/*/Data/Library/Caches"
      "${home}/Downloads/*.dmg"
      "${home}/Downloads/*.iso"
      "${home}/Library/Mobile Documents/com~apple~CloudDocs/Downloads/*.dmg"
      "${home}/Library/Mobile Documents/com~apple~CloudDocs/Downloads/*.iso"

      # ~/Sync links here. The macbook only receives this folder from
      # Syncthing, and gibson's backup holds it, so it's restored there and
      # syncs back
      "${home}/Library/Mobile Documents/com~apple~CloudDocs/Sync"

      # Previews of iCloud Photos; the originals are in iCloud
      "${home}/Pictures/Photos Library.photoslibrary"
      # Downloaded podcast episodes; subscriptions sync through iCloud
      "${home}/Library/Group Containers/243LU875E5.groups.com.apple.podcasts"
      # Xcode's derived data and simulators
      "${home}/Library/Developer"
      # UTM's VMs: rebuilt, and too large and changeable to back up daily
      "${home}/Library/Containers/com.utmapp.UTM"

      "${appSupport}/sops" # sops key: restored from a YubiKey, never backed up

      # Doom Emacs, as on gibson: its checkout and packages are rebuilt
      "${home}/.config/emacs/*"
      "!${home}/.config/emacs/.local"
      "${home}/.config/emacs/.local/straight"
      "${home}/.config/emacs/.local/cache/eln"
      "${home}/.config/emacs/.local/cache/comp"

      # Downloaded macOS assets
      "${appSupport}/com.apple.wallpaper"
      "${appSupport}/com.apple.mobileAssetDesktop"
      # Spotlight's index of app content and its knowledge graph: rebuilt
      # by macOS, large, and rewritten every day
      "${home}/Library/Metadata/CoreSpotlight"

      # Claude and Discord (Electron): VMs, downloaded binaries, caches,
      # logs and crash reports. Settings and logins are kept.
      "${appSupport}/Claude/vm_bundles"
      "${appSupport}/Claude/claude-code"
      "${appSupport}/Claude/claude-code-vm"
      "${appSupport}/Claude/claude-code-fixed"
      "${appSupport}/Claude/Cache"
      "${appSupport}/Claude/Cache.noindex"
      "${appSupport}/Claude/Code Cache"
      "${appSupport}/Claude/GPUCache"
      "${appSupport}/Claude/GPUPersistentCache"
      "${appSupport}/Claude/*Dawn*Cache"
      "${appSupport}/Claude/Shared Dictionary"
      "${appSupport}/Claude/Crashpad"
      "${appSupport}/discord/Cache"
      "${appSupport}/discord/Code Cache"
      "${appSupport}/discord/GPUCache"
      "${appSupport}/discord/Dawn*Cache"
      "${appSupport}/discord/Crashpad"
      "${appSupport}/discord/logs"
      "${appSupport}/discord/sentry"
      # Signal's downloaded update, fetched again when needed
      "${appSupport}/Signal/update-cache"

      # XIV on Mac: only its settings and plugins; the game, its Wine
      # prefix and Dalamud are re-downloaded
      "${appSupport}/XIV on Mac/*"
      "!${appSupport}/XIV on Mac/ffxivConfig"
      "!${appSupport}/XIV on Mac/installedPlugins"
      "!${appSupport}/XIV on Mac/devPlugins"
      "!${appSupport}/XIV on Mac/pluginConfigs"

      # Steam, as on gibson: only settings, userdata and app manifests
      "${appSupport}/Steam/*"
      "!${appSupport}/Steam/userdata"
      "!${appSupport}/Steam/config"
      "!${appSupport}/Steam/steamapps"
      "${appSupport}/Steam/steamapps/*"
      "!${appSupport}/Steam/steamapps/*.acf"

      # Battle.net: the launcher's own versions and caches
      "${appSupport}/Battle.net/Versions"
      "${appSupport}/Battle.net/BrowserCaches"
      "${appSupport}/Battle.net/Cache"
      "${appSupport}/Battle.net/Logs"
    ];
  };
}
