# webstandby — the standby reverse proxy behind haproxy, as a Proxmox LXC
# on the service VLAN. Deployed remotely over the LAN:
#   bootstrap/deploy.sh webstandby
# (root SSH is key-only, see features/servers/proxmox-lxc-server). The
# first deploy replaces the old Debian container, see
# bootstrap/servers/webstandby.sh.
#
# Never `switch` locally on this host: like the other servers, it can't
# fetch the private nix-secrets flake input. It has no secrets of its own:
# its keys are its own ACME certificates' keys, made on the host.
{ inputs }:
_: {
  imports = with inputs.self.modules.nixos; [
    web-proxy
    zabbix-agent
  ];

  features.system.proxmoxLxcServer = {
    address = "192.168.20.7";
    # the new container; the old Debian webstandby was 109
    vmid = 107;
  };

  # webServer, the primary
  features.servers.webProxy.peer = "192.168.20.5";

  services.zabbixAgent.settings.Hostname = "webstandby.home.arpa";

  system.stateVersion = "25.05"; # the lxc-staging image's
}
