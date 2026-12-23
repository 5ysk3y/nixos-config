# gibson's NixOS settings that no other host shares. Its profiles are in
# default.nix, and the larger pieces of its setup have a file each here.
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    (lib.modules.importApply ./backup.nix { inherit inputs; })
    ./bootstrap.nix
    ./disko.nix
    ./early-kms.nix
    (lib.modules.importApply ./rgb.nix { inherit inputs; })
    ./speakers.nix
    inputs.disko.nixosModules.disko
    inputs.self.modules.nixos.nvidia
    inputs.self.modules.nixos.steelseries
  ];

  # Builds for the aarch64 servers (the Raspberry Pis) under emulation.
  # Slow, but nearly everything comes ready-built from the binary cache.
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  networking = {
    useDHCP = false;
    dhcpcd.enable = false;

    timeServers = [ "192.168.1.1" ];

    networkmanager.enable = true;
  };

  users = {
    # The account itself is features/core/user
    users."${config.infra.host.username}" = {
      linger = true;
      extraGroups = [
        "networkmanager"
        "i2c"
      ];
      hashedPasswordFile = config.sops.secrets."system/gibson_user_pass".path;
    };
  };

  environment = {
    systemPackages = with pkgs; [
      ddcutil
      expect
      i2c-tools
      lm_sensors
      nix-prefetch-github
      openssl
      pulseaudio
      v4l-utils
      vim
      xdg-utils
    ];
  };

  services = {
    pipewire = {
      wireplumber = {
        enable = true;
        # The GPU's HDMI audio card on the profile the monitor speakers in
        # speakers.nix use. WirePlumber 0.5 consults these rules only when
        # it has no stored profile for the card (find-preferred-profile runs
        # after find-stored-profile), so a profile picked by hand in
        # pavucontrol still wins until its state is cleared.
        extraConfig."51-gibson-hdmi-profile" = {
          "device.profile.priority.rules" = [
            {
              matches = [ { "device.name" = "alsa_card.pci-0000_08_00.1"; } ];
              actions.update-props.priorities = [ "output:hdmi-stereo" ];
            }
          ];
        };
      };
    };

    udev = {
      extraRules = ''
        # The Logitech C920's tilt and zoom, set each time it's plugged in
        SUBSYSTEM=="video4linux", KERNEL=="video[0-9]*", ATTR{index}=="0", ATTRS{idVendor}=="046d", ATTRS{idProduct}=="082d", RUN+="${pkgs.v4l-utils}/bin/v4l2-ctl -d $devnode -c tilt_absolute=20000 -c zoom_absolute=150"
      '';
    };
  };

  programs = {
    # Libraries some games expect inside Steam's runtime
    steam.extraPackages = with pkgs; [
      libxcursor
      libXi
      libxinerama
      libxscrnsaver
      libpng
      libpulseaudio
      libvorbis
      stdenv.cc.cc.lib
      libkrb5
      keyutils
    ];

    gamemode.settings.gpu = {
      apply_gpu_optimisations = "accept-responsibility";
      gpu_device = 1;
    };
  };

  # Up to max-jobs × cores build processes run at once (Nix manual,
  # "Tuning Cores and Jobs"). 4 × 4 matches the 16 hardware threads
  nix.settings = {
    max-jobs = 4;
    cores = 4;
  };

  hardware = {
    i2c.enable = true;
    cpu.amd.updateMicrocode = true;
    bluetooth = {
      enable = true;
      powerOnBoot = true;
      settings = {
        ConnectionParameters = {
          MinInterval = 6;
          MaxInterval = 9;
          Latency = 44;
          Timeout = 216;
        };
      };
    };
  };

  # The user's password hash, read before users are created
  sops.secrets."system/gibson_user_pass".neededForUsers = true;

  features.system.pentesting.externalInterface = "enp7s0";

  features.system.sddm = {
    theme = "cyberpunk";
    kwinOutputConfig = ./applications/sddm/kwinoutputconfig.json;
  };

  # The NixOS release gibson was first installed with. Read the release
  # notes before changing it.
  system.stateVersion = "23.11";
}
