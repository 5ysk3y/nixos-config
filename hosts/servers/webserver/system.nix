# webServer — the primary reverse proxy behind haproxy, and one of AdGuard's
# two DNS resolvers, on a Raspberry Pi 5. It's separate hardware on purpose:
# proxied sites and DNS keep working while Proxmox, which runs webstandby
# and the other resolver, is down. Deployed remotely over the LAN:
#   bootstrap/deploy.sh webserver
# (root SSH is key-only, see features/servers/server-base). The first
# deploy replaces the old Pi 2B, see bootstrap/servers/webserver.sh.
#
# Never `switch` locally on this host: like the other servers, it can't
# fetch the private nix-secrets flake input. It has no secrets of its own:
# its keys are its own ACME certificates' keys, made on the host.
{ inputs }:
_: {
  imports = with inputs.self.modules.nixos; [
    unbound-resolver
    web-proxy
    zabbix-agent
  ];

  features.servers = {
    base.address = "192.168.20.5";
    # the Pi 5's four cores
    unboundResolver.threads = 4;
    # webstandby
    webProxy.peer = "192.168.20.7";
  };

  services.zabbixAgent.settings.Hostname = "webServer.home.arpa";

  system.stateVersion = "26.11"; # the pi-staging image's
}
