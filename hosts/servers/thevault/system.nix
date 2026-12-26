# theVault — Vaultwarden, Proxmox LXC, deployed remotely over the LAN
# from any machine which already has nix-secrets access:
#   bootstrap/deploy.sh thevault
# (root SSH is key-only, see features/servers/proxmox-lxc-server).
#
# Never `switch` locally on this host: it can't fetch the private
# nix-secrets flake input, so it can't evaluate this flake at all.
#
# No secrets live in this file or anywhere under the Nix store on this
# host. Vaultwarden's env file is delivered as a plain root:root 0600 file
# outside the store by bootstrap/servers/thevault.sh (via bootstrap/deploy.sh).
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

  system.stateVersion = "25.05";
}
