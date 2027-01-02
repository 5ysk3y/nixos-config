{ config, pkgs, ... }:
{
  # atticd's HS256 signing secret is in /var/lib/attic/env, delivered by
  # bootstrap/servers/attic.sh. systemd reads an EnvironmentFile as root
  # before dropping to atticd's user, so root can own it.
  services.atticd = {
    enable = true;
    user = "atticd";
    group = "atticd";
    environmentFile = "/var/lib/attic/env";
    settings = {
      listen = "[::]:8080";
      allowed-hosts = [
        "attic.home.arpa"
        "attic.taileda465.ts.net"
        "attic.taileda465.ts.net:8080"
        # The other servers, which use its address
        "${config.features.servers.base.address}:8080"
      ];
      database.url = "sqlite:///var/lib/atticd/server.db?mode=rwc";
      storage = {
        type = "local";
        path = "/mnt/attic-cache";
      };
      # 8 times attic's documented sizes (book/src/admin-guide/chunking.md).
      # Each chunk is its own file on the NFS share and several database
      # writes, and every client's uploads share SQLite's single writer, so
      # small chunks made CI's pushes slow and failed large NARs with
      # "database is locked". Bigger chunks deduplicate less. Changing these
      # stops existing chunks being reused until the cache turns over
      # (2-week retention).
      chunking = {
        nar-size-threshold = 1048576;
        min-size = 524288;
        avg-size = 1048576;
        max-size = 2097152;
      };
      # attic compresses up to 10 chunks at once per upload, and the
      # container has 1 GB of memory. Level 3 needs about 35 MB for that
      # where attic's default, 8, needs 87, and is about 4 times faster. At
      # this chunk size the files still come out no bigger than level 8 made
      # them from 128 KiB chunks.
      compression = {
        type = "zstd";
        level = 3;
      };
      garbage-collection = {
        interval = "12 hours";
        default-retention-period = "2 weeks";
      };
    };
  };

  # uid/gid pinned to match ownership on the existing NFS-backed
  # /mnt/attic-cache bind mount — do not renumber without also chowning
  # the storage path.
  users.users.atticd = {
    isSystemUser = true;
    group = "atticd";
    uid = 990;
  };
  users.groups.atticd.gid = 990;

  # CI runners reach the cache API over Tailscale. Only :8080 is open on
  # the tailnet interface; everything else there (sshd included) stays
  # closed.
  networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts = [
    8080
  ];

  # Explicit allowlist for the plain-HTTP :8080 API — everything else is
  # denied. The reverse proxies serve it as attic.home.arpa, and every
  # server fetches from it (homeCacheUrl in features/servers/server-base),
  # so a new server needs adding here.
  features.system.firewallAllowlist."8080" = [
    "192.168.20.5" # webServer
    "192.168.20.7" # webstandby
    "192.168.20.9" # theVault
    "192.168.10.230" # ca
  ];

  environment.systemPackages = [
    pkgs.attic-client
  ];
}
