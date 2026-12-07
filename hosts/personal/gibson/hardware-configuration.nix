{
  config,
  pkgs,
  modulesPath,
  ...
}:

{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  boot = {
    kernelPackages = pkgs.linuxPackages_zen;
    kernelModules = [
      "ntsync"
    ];
    blacklistedKernelModules = [
      "ath12k_pci"
      "ath12k"
    ];
    kernelParams = [
      "quiet"
      "splash"
      "acpi_enforce_resources=lax"
      "video=DP-1:2560x1440@144"
      "video=DP-2:d"
      "video=HDMI-A-1:d"
      "zswap.enabled=1"
      "zswap.compressor=lz4"
      "zswap.max_pool_percent=20"
      "zswap.shrinker_enabled=1"
      "pcie_aspm=off"
    ];
    loader = {
      timeout = 0;
      systemd-boot = {
        enable = true;
        configurationLimit = 10;
      };
      efi.canTouchEfiVariables = true;
    };
    # The system disk's LUKS device, filesystems, swap and resume device
    # come from disko.nix
    initrd = {
      availableKernelModules = [
        "nvme"
        "xhci_pci"
        "ahci"
        "usbhid"
        "sd_mod"
      ];
    };
    plymouth = {
      enable = true;
      theme = "hexagon_hud";
      themePackages = with pkgs; [
        (adi1090x-plymouth-themes.override {
          selected_themes = [ "hexagon_hud" ];
        })
      ];
    };
    # 2 keeps critical messages off the screen (they still reach the
    # journal). Any text printed to the screen makes fbcon take over the
    # console, and when that happens during a hibernate resume it can
    # deadlock with the NVIDIA driver's resume and hang the machine. The
    # trigger seen was ACPI's critical "Hardware changed while
    # hibernated" message.
    consoleLogLevel = 2;
  };

  # The games disk; the system disk is in disko.nix
  # nofail: if the disk is missing or fails, boot carries on without it
  # instead of dropping to emergency mode (systemd.mount(5)). The mount
  # still waits the default 90s for the device.
  fileSystems."/home/${config.infra.host.username}/games" = {
    device = "/dev/disk/by-label/GAMES";
    fsType = "ext4";
    options = [ "nofail" ];
  };

  hardware = {
    enableAllFirmware = true;

    graphics = {
      enable = true;
      enable32Bit = true;
    };

  };
}
