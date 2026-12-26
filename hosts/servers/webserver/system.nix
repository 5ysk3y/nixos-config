# webServer — the primary reverse proxy behind haproxy, and one of AdGuard's
# two DNS resolvers, on a Raspberry Pi 5. It's separate hardware on purpose:
# proxied sites and DNS keep working while Proxmox, which runs webstandby
# and the other resolver, is down. Deployed remotely over the LAN:
#   bootstrap/deploy.sh webserver
# (root SSH is key-only, see features/servers/server-base). The first
# deploy replaces the old Pi 2B, see bootstrap/servers/webserver.sh.
#
# Never `switch` locally on this host: like the other servers, it can't
# fetch the private nix-secrets flake input. Its secrets, for restic and
# the UPS, are plain files outside the store, delivered by
# bootstrap/servers/webserver.sh (via bootstrap/deploy.sh).
{ inputs }:
_: {
  imports = with inputs.self.modules.nixos; [
    restic-backup
    unbound-resolver
    ups-client
    web-proxy
    zabbix-agent
  ];

  features.servers = {
    base = {
      address = "192.168.20.5";
      hasSecrets = true;
    };
    # the Pi 5's four cores
    unboundResolver.threads = 4;
    # webstandby
    webProxy.peer = "192.168.20.7";
  };

  # The state Nix doesn't rebuild. Proxmox backs up the other servers whole,
  # but this one isn't a guest, so restic is its only backup.
  features.system.resticBackups.webserver = {
    paths = [
      "/etc/machine-id"
      "/etc/ssh" # host keys
      "/root"
      "/var/lib"
    ];
    exclude = [
      "/root/.cache"
      "/var/lib/systemd/coredump"
      # Delivered from nix-secrets by each deploy
      "/var/lib/ups-client-secrets"
      "/var/lib/webserver-secrets"
    ];
    # Append-only on rest-server (TLS, home CA): it can add snapshots but
    # never delete them; retention runs on backupServer.
    repository = "rest:https://backupServer.home.arpa:8000/webServer/";
    appendOnly = true;
    passwordFile = "/var/lib/webserver-secrets/restic-password";
    # RESTIC_REST_USERNAME=webServer and RESTIC_REST_PASSWORD
    environmentFile = "/var/lib/webserver-secrets/restic-rest-credentials";
    extraBackupArgs = [
      # The name the snapshots from before this host ran NixOS have.
      # Retention is per host, so under another name those would never expire.
      "--host"
      "webServer"
      "--tag"
      "nix"
    ];
  };

  services.zabbixAgent.settings.Hostname = "webServer.home.arpa";

  system.stateVersion = "26.11"; # the pi-staging image's
}
