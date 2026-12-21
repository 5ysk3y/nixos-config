{ config, inputs, ... }:
{
  # SD card image for the first boot of any new nix-based Raspberry Pi
  # (64-bit models: 3, 4, 400, 5, 500, CM4, CM5). Like lxc-staging, it only
  # has to boot and take a deploy: the host's own config replaces it.
  #
  # BUILD, on an aarch64-linux builder: the Mac's linux-builder (start it
  # with `linux-builder start`), or gibson through emulation:
  #   nix build .#nixosConfigurations.pi-staging.config.system.build.sdImage
  # The image lands in result/sd-image/. Write it with Raspberry Pi Imager
  # ("Use custom"), or:
  #   sudo dd if=result/sd-image/<name>.img of=/dev/sdX bs=4M status=progress conv=fsync
  # On first boot the root partition grows to fill the card.
  #
  # Update the Pi's bootloader firmware (EEPROM) first: NixOS never does.
  # In Raspberry Pi Imager, Misc utility images > Bootloader > SD card boot,
  # written to a spare card and booted once until the green light flashes
  # steadily.
  #
  # 192.168.20.150, on the service VLAN, is the same staging address
  # lxc-staging uses, so the Pi's switch port must be untagged on VLAN 20,
  # and only one new host can be mid-bootstrap at a time. Then:
  #   TARGET=root@192.168.20.150 bootstrap/deploy.sh <host>
  flake.nixosConfigurations.pi-staging = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      config.flake.modules.nixos.raspberry-pi-server
      {
        nixpkgs.hostPlatform = "aarch64-linux";
        networking.hostName = "pi-staging";
        features.servers.base.address = "192.168.20.150";
        system.stateVersion = "26.11";
      }
    ];
  };
}
