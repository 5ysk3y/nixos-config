{ config, inputs, ... }:
{
  # Reusable Proxmox staging image for bootstrapping any new nix-based LXC —
  # build it once, reuse the same tarball as a Proxmox CT template for every
  # new server going forward.
  #
  # BUILD
  #   nix build .#nixosConfigurations.lxc-staging.config.system.build.image
  # The tarball lands in result/tarball/. This is the same derivation
  # `nixos-rebuild build-image --image-variant proxmox-lxc` builds, but
  # without its warning that system.build.image is set: proxmox-lxc-server
  # imports the proxmox-lxc module at the top level, which the running
  # servers need.
  #
  # Once the container image is available in Proxmox:
  #   pct create <CTID> local:vztmpl/image-name.tar.xz \
  #     --unprivileged 1 \
  #     --features nesting=1 \
  #     --net0 name=eth0,bridge=vmbr0,tag=20,firewall=1 \
  #     --rootfs local-lvm:4 \
  #     --cores <NUM> \
  #     --memory <NUM> \
  #     --swap <NUM>
  #
  # 192.168.20.150, on the service VLAN (tag 20), is a fixed staging
  # address, safe to reuse serially: only one host is ever mid-bootstrap at
  # a time in this workflow, and each host's first real
  # `bootstrap/deploy.sh <host>` run moves it onto its own permanent static
  # IP, freeing .150 for the next one. A host bound for another VLAN also
  # needs its container's tag changed after that first deploy.
  flake.nixosConfigurations.lxc-staging = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      config.flake.modules.nixos.proxmox-lxc-server
      {
        nixpkgs.hostPlatform = "x86_64-linux";
        networking.hostName = "lxc-staging";
        features.system.proxmoxLxcServer.address = "192.168.20.150";
        system.stateVersion = "25.05";
      }
    ];
  };
}
