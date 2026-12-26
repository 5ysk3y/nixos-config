# attic — the binary cache, as a Proxmox LXC on the service VLAN. Deployed
# with bootstrap/deploy.sh, never switched locally
# (features/servers/server-base).
#
# Tailscale is here only so GitHub Actions runners can reach the cache API
# on :8080 (features/servers/attic-server opens that port on the tailnet).
# Deploys and admin go over the LAN.
{ inputs }:
_: {
  imports = with inputs.self.modules.nixos; [
    attic-server
    tailscale
  ];

  features.servers = {
    base = {
      address = "192.168.20.110";
      hasSecrets = true;
    };
    proxmox.vmid = 111;
  };

  system.stateVersion = "25.05"; # inherited from the original LXC install — do not bump to match other hosts
}
