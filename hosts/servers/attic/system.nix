# Attic binary cache — Proxmox LXC, deployed remotely over the LAN
# from any machine which already has nix-secrets access:
#   bootstrap/deploy.sh attic
# (root SSH is key-only, see features/servers/proxmox-lxc-server).
#
# Never `switch` locally on this host: it can't fetch the private
# nix-secrets flake input, so it can't evaluate this flake at all.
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
