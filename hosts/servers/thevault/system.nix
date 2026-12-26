# theVault — Vaultwarden, as a Proxmox LXC on the service VLAN. Deployed
# with bootstrap/deploy.sh, never switched locally
# (features/servers/server-base).
{ inputs }:
_: {
  imports = with inputs.self.modules.nixos; [
    vaultwarden
    zabbix-agent
  ];

  features.servers = {
    base = {
      address = "192.168.20.9";
      hasSecrets = true;
    };
    proxmox.vmid = 113;
  };

  services.zabbixAgent.settings.Hostname = "theVault.home.arpa";

  system.stateVersion = "25.05"; # the lxc-staging image's
}
