# The Raspberry Pi part of a server that boots from an SD card. The rest
# (address, SSH, garbage collection) is features/servers/server-base.
#
# nixpkgs' own aarch64 SD image sets up the card: a firmware partition with
# the Pi's boot files and U-Boot, which boots the generation that
# extlinux.conf on the root partition names. It covers the 64-bit Pis (3,
# 4, 400, 5, 500 and Compute Modules 4 and 5), with the mainline kernel.
# Importing it in the host itself, not only in the image, keeps the
# filesystems and boot loader the same after the first deploy.
{
  config,
  lib,
  modulesPath,
  ...
}:
{
  imports = [
    "${modulesPath}/installer/sd-card/sd-image-aarch64.nix"
  ];

  # The Pi 5's Ethernet would otherwise be named after its device tree
  # path (end0), and the Pi 4's eth0. server-base configures eth0.
  networking.usePredictableInterfaceNames = false;

  # The image is written with dd or Raspberry Pi Imager, uncompressed
  sdImage.compressImage = false;

  # Each generation's kernel and initrd stay on the root partition's /boot;
  # a few is enough to roll back with
  boot.loader.generic-extlinux-compatible.configurationLimit = lib.mkDefault 5;

  # Compressed swap in memory: the smallest Pis have 1 GB, and swapping to
  # the SD card would wear it out
  zramSwap.enable = true;

  # A Pi has no clock that survives a power cut, and the service VLAN can't
  # reach time servers on the internet, so it asks the router. By address,
  # not name: a Pi that runs a DNSSEC resolver may need the right time
  # before names resolve.
  networking.timeServers = [ "192.168.1.1" ];

  # The Pi 5's Ethernet (macb) stops sending for 5 seconds or more at
  # random, logged as "transmit queue 0 timed out". Raspberry Pi's kernel
  # has the fix, but mainline doesn't yet, so load a patched copy of the
  # driver. The one built into the kernel is kept from starting, as it
  # would claim the port first. Udev loads the copy when it finds the port.
  # Other models' Ethernet uses other drivers.
  # Tracked in ./_overlay-entries.nix, which says when to remove it.
  boot = {
    extraModulePackages = [
      (config.boot.kernelPackages.callPackage ./_macb-rp1.nix { })
    ];
    kernelParams = [ "initcall_blacklist=macb_driver_init" ];
  };

  # The first workaround for the same stalls, which only made them rarer.
  # Large frames that the hardware splits up (TSO) set some of them off, so
  # split them in the kernel. It matches the driver, so other models keep
  # their offloads. Also tracked in ./_overlay-entries.nix.
  systemd.network.links."10-macb-offloads" = {
    matchConfig.Driver = "macb";
    linkConfig = {
      TCPSegmentationOffload = false;
      GenericSegmentationOffload = false;
      ScatterGather = false;
    };
  };

  # The Pi 5's temperature sensor and fan. It only applies to the Pi 5's
  # own device tree files, so other models ignore it. Remove it once the
  # mainline kernel describes them itself.
  hardware.deviceTree.overlays = [
    {
      name = "pi5-fan";
      filter = "rpi-5-b.dtb";
      dtsFile = ./pi5-fan.dts;
    }
  ];
}
