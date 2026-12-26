# webstandby — the standby reverse proxy behind haproxy, as a Proxmox LXC
# on the service VLAN. Deployed with bootstrap/deploy.sh, never switched
# locally (features/servers/server-base). It has no secrets to deliver: its
# only keys are its ACME certificates', made on the host.
{ inputs }:
_: {
  imports = with inputs.self.modules.nixos; [
    web-proxy
    zabbix-agent
  ];

  features.servers = {
    base.address = "192.168.20.7";
    proxmox.vmid = 107;
    # webServer, the primary
    webProxy.peer = "192.168.20.5";
  };

  services.zabbixAgent.settings.Hostname = "webstandby.home.arpa";

  system.stateVersion = "25.05"; # the lxc-staging image's
}
