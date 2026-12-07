{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./applications/waybar/waybar.nix
  ];

  home = {
    # The Home Manager release this host was first set up with. Read the
    # release notes before changing it.
    stateVersion = "23.11";

    pointerCursor.enable = true;

    sessionVariables = {
      NIXOS_OZONE_WL = 1;
      QT_SCALE_FACTOR_ROUNDING_POLICY = "RoundPreferFloor";
    };

    packages = with pkgs; [
      fontconfig
      grimblast
      jq
      keyutils
      libnotify
      fastfetch
      wl-clipboard
    ];
  };

  # The animated wallpaper on every monitor. mpv 0.42.0 grows by about
  # 2 GB a day looping this file, so the cgroup caps it. Above MemoryHigh
  # the leaked pages, which are never touched again, are pushed to swap,
  # and once MemorySwapMax is used up the kernel kills it and systemd
  # restarts it, about every two days.
  systemd.user.services.mpvpaper = {
    Unit = {
      Description = "Animated wallpaper";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecCondition = "${pkgs.runtimeShell} -c '[ -n \"$WAYLAND_DISPLAY\" ]'";
      ExecStart = "${lib.getExe pkgs.mpvpaper} \"*\" \"${config.xdg.configHome}/Wallpapers/Cyberpunk/Cyberpunk-2077-Game-4K-Animated-Desktop.mp4\" --mpv-options=profile=wallpaper";
      Restart = "always";
      RestartSec = 1;
      MemoryHigh = "1G";
      MemoryMax = "1536M";
      MemorySwapMax = "4G";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # OpenRGB's device and profile settings (services.hardware.openrgb)
  xdg.configFile."OpenRGB/OpenRGB.json".source = ./applications/openrgb/openrgb.json;

  programs = {
    git.settings.user.signingKey = "7D73BA8CF10F7F67";

    # A smaller UI font than Stylix's applications size. mkForce beats the
    # value Stylix sets; pages keep the default font size Stylix gives them.
    qutebrowser.settings.fonts.default_size = lib.mkForce "8pt";
  };

  features = {
    home = {
      hyprland = {
        luaConfig = ./applications/hypr/hyprland-host.lua;
        # The BenQ (cm = "hdr" in hyprland-host.lua) otherwise wakes in its
        # HDR emulation mode
        hdrOutputs = [ "desc:BNQ BenQ EX2780Q 66L07726019" ];
      };

      # The clock and password field on the middle monitor, and the
      # three-monitor wallpaper across all three
      hyprlock = {
        primaryMonitor = "DP-1";
        wallpapers =
          let
            dir = "${config.xdg.configHome}/Wallpapers/3monitor";
          in
          {
            DP-1 = "${dir}/hackers_middle.png";
            DP-2 = "${dir}/hackers_left.png";
            HDMI-A-1 = "${dir}/hackers_right.png";
          };
      };

      media.hwdec = "nvdec";

      # The combined HDMI / external-speaker sink (speakers.nix)
      waylandIdleInhibit.sinks = [ "HDMI / External" ];

      mako = {
        output = "DP-1";
      };

      syncthing = {
        enable = true;

        folders.sync = {
          enable = true;
          path = config.infra.host.syncthingPath;
          type = "sendreceive";
          peers = [ "syncMaster" ];

          bootstrap = {
            enable = true;
          };
        };
      };
    };
  };
}
