# ca — step-ca, the private ACME CA, as a Proxmox LXC on the mgmt VLAN.
# Deployed remotely over the LAN from any machine which already has
# nix-secrets access:
#   bootstrap/deploy.sh ca
# (root SSH is key-only, see features/servers/proxmox-lxc-server). The
# first deploy goes to the staging address, see bootstrap/servers/ca.sh.
#
# Never `switch` locally on this host: like attic and theVault, it can't
# fetch the private nix-secrets flake input.
#
# pki/ holds only public files: the root and intermediate certificates,
# and the admin provisioner's public key.
{ inputs }:
_: {
  imports = with inputs.self.modules.nixos; [
    step-ca
    zabbix-agent
  ];

  features.servers = {
    base = {
      address = "192.168.10.230";
      hasSecrets = true;
    };
    proxmox.vmid = 101;
    stepCa = {
      dnsName = "ca.home.arpa";
      rootCert = ./pki/root_ca.crt;
      intermediateCert = ./pki/intermediate_ca.crt;
      adminKey = ./pki/admin.pub.json;
      clients = [
        # mgmt hosts with an ACME client, and theMonitor's health check
        "192.168.10.10" # Proxmox
        "192.168.10.220" # pbs
        "192.168.10.3" # theMonitor
        "192.168.10.250" # backupServer
        # service hosts with an ACME client, let through by the router's
        # acme-clients-to-ca rule
        "192.168.20.5" # webServer
        "192.168.20.7" # webstandby
        "192.168.20.165" # syncthing hub
        "192.168.20.9" # theVault
        # the step CLI on my machines
        "192.168.1.100"
        "192.168.1.113"
        "10.6.0.4"
      ];
    };
  };

  services.zabbixAgent.settings.Hostname = "ca.home.arpa";

  system.stateVersion = "25.05"; # the lxc-staging image's
}
