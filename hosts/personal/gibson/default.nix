{
  config,
  inputs,
  lib,
  ...
}:
let
  testInstall =
    args:
    config.flake.nixosConfigurations.gibson.extendModules {
      modules = [ (import ./test-install.nix args) ];
    };
in
{
  infra.hosts.gibson = {
    kind = "nixos";
    system = "x86_64-linux";

    systemModule = lib.modules.importApply ./system.nix { inherit inputs; };
    homeModule = ./home.nix;
    overlayEntries = ./overlays/overlay-entries.nix;

    systemProfiles = with config.infra.profiles.nixos; [
      base
      personal
      desktop
    ];

    homeProfiles = with config.infra.profiles.homeManager; [
      common
      personal
      desktop
    ];
  };

  # gibson installed somewhere other than its own NVMe, to rehearse a
  # reinstall (see test-install.nix and bootstrap/README.md)
  flake.nixosConfigurations = {
    # On gibson itself, to an external USB disk
    gibson-test-usb = testInstall {
      device = "/dev/disk/by-id/usb-SET-ME";
      initrdModules = [
        "usb_storage"
        "uas"
      ];
    };
    # In a VM, to a virtio disk with the serial number gibson-test
    gibson-test-vm = testInstall {
      device = "/dev/disk/by-id/virtio-gibson-test";
      initrdModules = [
        "virtio_pci"
        "virtio_blk"
      ];
    };
  };
}
