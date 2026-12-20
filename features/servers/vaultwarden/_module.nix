{
  config,
  pkgs,
  ...
}:
let
  certName = "thevault.home.arpa";
  certDir = config.security.acme.certs.${certName}.directory;
in
{
  # Back up the whole data folder, so anything Vaultwarden adds is covered
  # without editing this: config.json (admin-panel settings, which override the
  # environment) only appears once a setting is saved there. The live database
  # is excluded in favour of the consistent copy in backup data.
  features.system.resticBackups.vaultwarden = {
    paths = [ "/var/lib/vaultwarden" ];
    exclude = [
      "/var/lib/vaultwarden/db.sqlite3"
      "/var/lib/vaultwarden/db.sqlite3-shm"
      "/var/lib/vaultwarden/db.sqlite3-wal"
      "/var/lib/vaultwarden/icon_cache" # re-downloaded on demand
      "/var/lib/vaultwarden/tmp"
    ];
    # Append-only on rest-server (TLS, home CA): thevault can add snapshots
    # but never delete them; retention runs on backupServer.
    repository = "rest:https://backupServer.home.arpa:8000/bitwarden/";
    appendOnly = true;
    passwordFile = "/var/lib/vaultwarden-secrets/restic-password";
    # RESTIC_REST_USERNAME=bitwarden and RESTIC_REST_PASSWORD, pushed by
    # bootstrap/servers/thevault.sh
    environmentFile = "/var/lib/vaultwarden-secrets/restic-rest-credentials";
    extraBackupArgs = [
      "--tag"
      "nix"
    ];
    # The copy is checked before it's backed up, so a bad copy fails this
    # run instead of turning up at restore time
    backupPrepareCommand = ''
      set -eu
      mkdir -p /var/lib/vaultwarden/backup
      ${pkgs.sqlite}/bin/sqlite3 /var/lib/vaultwarden/db.sqlite3 ".backup '/var/lib/vaultwarden/backup/db.sqlite3'"
      result=$(${pkgs.sqlite}/bin/sqlite3 /var/lib/vaultwarden/backup/db.sqlite3 "PRAGMA integrity_check")
      if [ "$result" != ok ]; then
        echo "database copy failed its integrity check: $result" >&2
        exit 1
      fi
    '';
  };

  # Vaultwarden's secret env file (ADMIN_TOKEN, YUBICO_SECRET_KEY) lives at
  # /var/lib/vaultwarden-secrets/env, a plain root:root 0600 file outside
  # the Nix store — delivered by bootstrap/servers/thevault.sh (via deploy.sh) from
  # nix-secrets. This host has no age key and no sops-nix module.
  services.vaultwarden = {
    enable = true;
    environmentFile = "/var/lib/vaultwarden-secrets/env";
    config = {
      DOMAIN = "https://bitwarden.home.arpa";
      ROCKET_ADDRESS = "0.0.0.0";
      ROCKET_PORT = 8000;
      # TLS on the hop from the reverse proxies, which check it against the
      # home root. Rocket reads the files when it starts, so a renewal
      # restarts Vaultwarden.
      ROCKET_TLS = ''{certs="${certDir}/fullchain.pem",key="${certDir}/key.pem"}'';
      SENDS_ALLOWED = true;
      INCOMPLETE_2FA_TIME_LIMIT = 3;
      DISABLE_ICON_DOWNLOAD = false;
      SIGNUPS_ALLOWED = false;
      SIGNUPS_VERIFY = false;
      SIGNUPS_VERIFY_RESEND_TIME = 3600;
      SIGNUPS_VERIFY_RESEND_LIMIT = 6;
      INVITATIONS_ALLOWED = true;
      EMERGENCY_ACCESS_ALLOWED = true;
      EMAIL_CHANGE_ALLOWED = true;
      PASSWORD_ITERATIONS = 600000;
      PASSWORD_HINTS_ALLOWED = true;
      SHOW_PASSWORD_HINT = false;
      INVITATION_ORG_NAME = "Vaultwarden";
      IP_HEADER = "X-Real-IP";
      ICON_REDIRECT_CODE = 302;
      ICON_CACHE_TTL = 2592000;
      ICON_CACHE_NEGTTL = 259200;
      ICON_DOWNLOAD_TIMEOUT = 10;
      HTTP_REQUEST_BLOCK_NON_GLOBAL_IPS = true;
      DISABLE_2FA_REMEMBER = false;
      AUTHENTICATOR_DISABLE_TIME_DRIFT = false;
      REQUIRE_DEVICE_EMAIL = false;
      RELOAD_TEMPLATES = false;
      LOG_TIMESTAMP_FORMAT = "%Y-%m-%d %H:%M:%S.%3f";
      ADMIN_SESSION_LIFETIME = 20;
      INCREASE_NOTE_SIZE_LIMIT = false;
      YUBICO_CLIENT_ID = "107284";
    };
  };

  systemd.tmpfiles.rules = [
    "d /var/lib/vaultwarden-secrets 0700 root root -"
  ];

  environment.systemPackages = [
    pkgs.vaultwarden # for `vaultwarden hash` if the admin token ever needs regenerating
  ];

  # The certificate comes from the home ACME CA by HTTP-01: lego listens on
  # port 80 only while it orders or renews. 60-day certificates, renewed with
  # 30 days left.
  security.acme = {
    acceptTerms = true;
    certs.${certName} = {
      server = "https://ca.home.arpa/acme/acme/directory";
      listenHTTP = ":80";
      keyType = "ec256";
      validMinDays = 30;
      group = "vaultwarden";
      reloadServices = [ "vaultwarden.service" ];
    };
  };

  # Start only once a certificate exists. On a new host that's the
  # placeholder the ACME module makes first, replaced by the real one.
  systemd.services.vaultwarden = {
    wants = [ "acme-${certName}.service" ];
    after = [ "acme-${certName}.service" ];
  };

  features.system.firewallAllowlist = {
    # The reverse proxies on the service VLAN
    "8000" = [
      "192.168.20.5"
      "192.168.20.7"
    ];
    # The CA's HTTP-01 check
    "80" = [ "192.168.10.230" ];
  };
}
