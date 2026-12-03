# Gibson NixOS Main Configuration
{
  config,
  lib,
  pkgs,
  vars,
  inputs,
  ...
}:
let
  # Each kind of sleep reaches one of these targets once it has woken up
  sleepTargets = [
    "suspend.target"
    "hibernate.target"
    "hybrid-sleep.target"
    "suspend-then-hibernate.target"
  ];

  # The desk lighting colour, which the case breathes in (openrgb-breathe)
  rgbColour = "0000FF";
  openrgbPort = config.services.hardware.openrgb.server.port;
in
{
  imports = [
    ./hardware-configuration.nix
    ./backup.nix
    ./bootstrap.nix
    ./disko.nix
    ./early-kms.nix
    inputs.disko.nixosModules.disko
    inputs.self.modules.nixos.nvidia
    inputs.self.modules.nixos.steelseries
  ];

  networking = {
    useDHCP = false;
    dhcpcd.enable = false;

    timeServers = [ "192.168.1.1" ];

    networkmanager = {
      enable = true;
    };
  };

  users = {
    # The account itself is features/core/user
    users."${vars.username}" = {
      linger = true;
      extraGroups = [
        "networkmanager"
        "i2c"
      ];
      hashedPasswordFile = config.sops.secrets."system/gibson_user_pass".path;
    };
  };

  systemd = {
    services = {
      reenable-monitors = {
        description = "Re-enable DRM outputs forced off for Plymouth boot splash";
        after = [ "plymouth-quit.service" ];
        before = [ "display-manager.service" ];
        wantedBy = [ "graphical.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = pkgs.writeShellScript "reenable-side-monitors" ''
            for conn in DP-2 HDMI-A-1; do
                for f in /sys/class/drm/card*-$conn/status; do
                [ -e "$f" ] && echo detect > "$f"
                done
            done
          '';
        };
      };

      # The RAM stays powered while suspended, and so do the RGB controllers
      # on its sticks, which keep showing their last colour. Setting them
      # black first keeps the case dark. openrgb-breathe stops first (it
      # conflicts with sleep.target) so it can't light them again.
      # rgb-restore-after-sleep sets the desk lighting again on wake.
      rgb-off-before-sleep = {
        description = "Turn the RGB lighting off before sleep";
        wantedBy = [ "sleep.target" ];
        before = [ "sleep.target" ];
        after = [ "openrgb-breathe.service" ];
        serviceConfig = {
          Type = "oneshot";
          User = vars.username;
          ExecStart = "${config.services.hardware.openrgb.package}/bin/openrgb -c 000000 -m Direct";
          # Never hold up the sleep for long
          TimeoutStartSec = 20;
        };
      };

      # Given colour options, the server sets every device to the desk colour
      # once it has found them, then keeps serving. openrgb-breathe takes over
      # the case from there. The mouse keeps this static colour.
      openrgb.serviceConfig.ExecStart = lib.mkForce (
        lib.escapeShellArgs [
          (lib.getExe config.services.hardware.openrgb.package)
          "--server"
          "--server-port"
          openrgbPort
          "-c"
          rgbColour
          "-m"
          "Direct"
        ]
      );

      # The OpenRGB server finds its devices only when it starts. A hibernate
      # restores it as it was, but the RAM sticks and USB devices have lost
      # power and come back reset, so its view of them is stale. Restarting
      # it after every sleep finds them again as they are now and sets the
      # desk lighting on them.
      rgb-restore-after-sleep = {
        description = "Restart OpenRGB to restore the RGB lighting after sleep";
        wantedBy = sleepTargets;
        after = sleepTargets;
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${pkgs.systemd}/bin/systemctl restart openrgb.service";
        };
      };

      # Breathes the case lighting in step through the OpenRGB server. The
      # controllers' own breathing modes run at their own speeds and the RAM
      # has none, so one clock drives them all instead. It starts and
      # restarts with the server, so rgb-restore-after-sleep brings it back
      # on wake. The mouse stays static, since a wireless mouse would spend
      # battery taking 25 updates a second.
      openrgb-breathe = {
        description = "Breathe the RGB lighting in step";
        wantedBy = [ "openrgb.service" ];
        partOf = [ "openrgb.service" ];
        after = [ "openrgb.service" ];
        conflicts = [ "sleep.target" ];
        before = [ "sleep.target" ];
        environment = {
          BREATHE_COLOUR = rgbColour;
          BREATHE_PERIOD = "8";
          BREATHE_EXCLUDE = "Aerox";
          OPENRGB_PORT = toString openrgbPort;
        };
        serviceConfig = {
          ExecStart = "${
            pkgs.python3.withPackages (ps: [ ps.openrgb-python ])
          }/bin/python -I ${./applications/openrgb/breathe.py}";
          # Until the server is listening, and whenever it goes away
          Restart = "always";
          RestartSec = 3;
          DynamicUser = true;
          PrivateDevices = true;
          ProtectHome = true;
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
          ];
        };
      };
    };
  };

  # List packages installed in system profile. To search, run: $ nix search wget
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

  # Security Ruleset
  services = {
    pipewire = {
      wireplumber = {
        enable = true;
        # The GPU's HDMI audio card on the profile the combined sink below
        # uses. WirePlumber 0.5 consults these rules only when it has no
        # stored profile for the card (find-preferred-profile runs after
        # find-stored-profile), so a profile picked by hand in pavucontrol
        # still wins until its state is cleared.
        extraConfig."51-gibson-hdmi-profile" = {
          "device.profile.priority.rules" = [
            {
              matches = [ { "device.name" = "alsa_card.pci-0000_08_00.1"; } ];
              actions.update-props.priorities = [ "output:hdmi-stereo" ];
            }
          ];
        };
      };

      # priority.session makes the combined sink WirePlumber's default when
      # no default sink has been chosen (or the chosen one is missing)
      extraConfig = {
        pipewire-pulse = {
          "00-combined-sink" = {
            "pulse.cmd" = [
              {
                cmd = "load-module";
                args = "module-combine-sink sink_name=HDMI_External sink_properties='device.description=\"HDMI / External\" priority.session=2000' slaves=alsa_output.pci-0000_0a_00.4.analog-stereo,alsa_output.pci-0000_08_00.1.hdmi-stereo";
              }
            ];
          };
        };
      };
    };

    udev = {
      extraRules = ''
        # Logitech C920 HD Pro Webcam Default Settings
        SUBSYSTEM=="video4linux", KERNEL=="video[0-9]*", ATTR{index}=="0", ATTRS{idVendor}=="046d", ATTRS{idProduct}=="082d", RUN+="${pkgs.v4l-utils}/bin/v4l2-ctl -d $devnode -c tilt_absolute=20000 -c zoom_absolute=150"

        # Backlight control
        KERNEL=="i2c-[0-9]*", GROUP="i2c", MODE="0660"
      '';
    };

    hardware = {
      openrgb = {
        enable = true;
        motherboard = "amd";
      };
    };
  };

  # End Services

  # Start Programs

  programs = {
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

  sops = {
    secrets = {
      # System
      "system/gibson_user_pass" = {
        neededForUsers = true;
      };
    };

  };

  features.system.pentesting.externalInterface = "enp7s0";

  features.system.sddm = {
    theme = "cyberpunk";
    kwinOutputConfig = ./applications/sddm/kwinoutputconfig.json;
  };

  system.stateVersion = "23.11"; # Did you read the comment?
}
