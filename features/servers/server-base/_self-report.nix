# Tells my personal machines which system this server is running, so
# .githooks/post-merge can see whether it's behind main, whichever machine
# deployed it last. It answers any HTTP request with the store path of
# /run/current-system, which isn't a secret, so it needs no key and no
# YubiKey touch.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.features.servers.base;

  # The request is read and ignored: closing the connection with it unread
  # could reset it before the client has the answer
  report = pkgs.writeShellScript "self-report" ''
    while IFS= read -r line && [ -n "''${line%$'\r'}" ]; do :; done
    printf 'HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\n\r\n%s\n' \
      "$(${pkgs.coreutils}/bin/readlink /run/current-system)"
  '';
in
{
  options.features.servers.base = {
    selfReportPort = lib.mkOption {
      type = lib.types.port;
      default = 9180;
      description = "TCP port the server reports its running system on, to sshAllowedSources only.";
    };
    hasSecrets = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether bootstrap/servers/<host>.sh delivers secrets. A hash that
        changes with nix-secrets then becomes part of the system, so a
        changed secret shows up as a changed system. deploy.sh delivers secrets before it switches, so
        a server running that system has them.
      '';
    };
  };

  config = {
    # A hash of nix-secrets' store path, which follows its content. Without
    # the string context, so nix-secrets itself isn't copied to the server.
    environment.etc."nix-secrets-version" = lib.mkIf cfg.hasSecrets {
      text = builtins.hashString "sha256" (
        builtins.unsafeDiscardStringContext config.infra.host.secretsPath
      );
    };

    features.system.firewallAllowlist.${toString cfg.selfReportPort} = cfg.sshAllowedSources;

    systemd.sockets.self-report = {
      description = "Report the running system";
      wantedBy = [ "sockets.target" ];
      # Only on the LAN address, so attic doesn't answer on the tailnet.
      # FreeBind, as the socket can start before eth0 has the address.
      listenStreams = [ "${cfg.address}:${toString cfg.selfReportPort}" ];
      socketConfig = {
        Accept = true;
        FreeBind = true;
        MaxConnections = 8;
      };
    };
    systemd.services."self-report@" = {
      description = "Report the running system";
      serviceConfig = {
        ExecStart = report;
        StandardInput = "socket";
        StandardOutput = "socket";
        StandardError = "journal";
        DynamicUser = true;
        # A client that connects and sends nothing
        RuntimeMaxSec = 10;
      };
    };
  };
}
