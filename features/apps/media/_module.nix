{
  config,
  lib,
  pkgs,
  hostname,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;

  # Hardware decoding, in the main config and the wallpaper profile
  hwdec = lib.optionalAttrs (config.features.home.media.hwdec != null) {
    inherit (config.features.home.media) hwdec;
    hwdec-codecs = "all";
  };

  # q closes the window and returns focus to the previous workspace
  hyprlandQuit = "run \"/bin/sh\" \"-c\" \"$(which hyprctl) --batch 'dispatch hl.dsp.window.close(); dispatch hl.dsp.focus({ workspace = [[m-1]] })'\"";

  # Surround tracks (5.1, 7.1) folded down to stereo with the dialogue up
  # front and the gap between quiet and loud scenes narrowed, as a cinema
  # mix played straight to stereo speakers buries voices under the effects.
  # pan's "<" scales each side so it can't clip, and dynaudnorm then levels
  # the result. aformat first lays every surround layout out as 7.1, so pan
  # finds the channels it names. Stereo tracks never enter this profile.
  surroundProfile = {
    profile-desc = "Fold surround down to stereo with clear dialogue";
    profile-cond = ''get("audio-params/channel-count", 2) > 2'';
    profile-restore = "copy";
    af = "lavfi=[aformat=channel_layouts=7.1,pan=stereo|FL<1.0*FC+0.6*FL+0.4*SL+0.3*BL+0.5*LFE|FR<1.0*FC+0.6*FR+0.4*SR+0.3*BR+0.5*LFE,dynaudnorm=f=150:g=15:p=0.9:m=8]";
  };

  # qutebrowser's profile, for yt-dlp's cookies
  qutebrowserData =
    if isDarwin then "~/Library/Application Support/qutebrowser" else "~/.local/share/qutebrowser";
in
{
  options.features.home.media.hwdec = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "nvdec";
    description = "mpv's hwdec; null leaves mpv's default (software decoding).";
  };

  config = lib.mkMerge [
    {
      home.packages = [
        # VLC is built from source on Linux only; vlc-bin is the upstream
        # macOS app
        (if isDarwin then pkgs.vlc-bin else pkgs.vlc)
      ];

      programs = {
        mpv = {
          enable = true;

          config = {
            geometry = "25%+10+10/1";
            osc = "yes";
            ontop = "yes";

            user-agent = "Mozilla/5.0";
            cache = "yes";
            save-position-on-quit = "yes";
            ytdl-format = "bestvideo+bestaudio";
            stream-buffer-size = "5MiB";
            demuxer-max-bytes = "1G";

            volume = 90;
          }
          // hwdec;
        };

        yt-dlp = {
          enable = true;
          settings = {
            cookies-from-browser = "chromium:'${qutebrowserData}'";
          };
        };
      };
    }

    # The Hyprland desktop: Wayland and PipeWire output, the wallpaper
    # profile, MPRIS, and the Linux-only apps
    (lib.mkIf isLinux {
      # jellyfin-mpv-shim's login to the Jellyfin server
      sops.secrets."services/jellyfin/creds".path =
        "${config.xdg.configHome}/jellyfin-mpv-shim/cred.json";

      xdg.configFile = {
        # Settings, with the player named after this machine in Jellyfin.
        # force replaces a conf.json that isn't Home Manager's, such as one
        # the app wrote itself.
        "jellyfin-mpv-shim/conf.json" = {
          text = builtins.toJSON (
            builtins.fromJSON (builtins.readFile ./files/jellyfin-mpv-shim/conf.json)
            // {
              player_name = hostname;
            }
          );
          force = true;
        };

        # mpv key bindings
        "jellyfin-mpv-shim/input.conf".text = ''
          q run "/bin/sh" "-c" "hyprctl --batch 'dispatch hl.dsp.window.close(); dispatch hl.dsp.focus({ workspace = [[m-1]] })'"
        '';

        "jellyfin-mpv-shim/mpv.conf".text =
          builtins.readFile ./files/jellyfin-mpv-shim/mpv.conf
          + "\n"
          + lib.generators.toINI { } { surround = surroundProfile; };
      };

      home.packages = with pkgs; [
        cider-2
        jellyfin-desktop
        jellyfin-mpv-shim
        mpvpaper
        pavucontrol
        playerctl
      ];

      programs = {
        imv.enable = true;

        mpv = {
          bindings.q = hyprlandQuit;

          config = {
            vo = "gpu-next";
            gpu-context = "wayland";
            gpu-api = "opengl";

            ao = "pipewire";

            vd-lavc-dr = "no";
            target-colorspace-hint-mode = "source";
          };

          profiles.surround = surroundProfile;

          profiles.wallpaper = {
            vo = "gpu";
            gpu-context = "wayland";
            gpu-api = "opengl";

            osc = "no";
            input-default-bindings = "no";
            input-vo-keyboard = "no";

            deband = "no";
            interpolation = "no";
            deinterlace = "no";

            correct-downscaling = "no";
            scale = "bilinear";
            cscale = "bilinear";
            dscale = "bilinear";
            tscale = "oversample";

            save-position-on-quit = "no";
            watch-later-options = "no";

            cache = "no";
            framedrop = "vo";

            loop-file = "inf";
            vf = "fps=30";
          }
          // hwdec;

          scripts = with pkgs; [
            mpvScripts.mpris
          ];
        };
      };
    })
  ];
}
