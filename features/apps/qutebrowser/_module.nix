{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Fills and copies Bitwarden logins. Comes with the rbw feature.
  quteRbw = import ./_qute-rbw {
    inherit lib pkgs;
    rbw = config.programs.rbw.package;
  };
  rbw = command: "spawn -u ${lib.getExe quteRbw} ${command}";
  withRbw = lib.mkIf config.programs.rbw.enable;

  # qutebrowser with its desktop entry starting it by store path. Claude
  # Desktop opens links through xdg-open with PATH cut down to system
  # directories, which leave out the Home Manager profile qutebrowser is in.
  qutebrowser = pkgs.symlinkJoin {
    name = "qutebrowser-${pkgs.qutebrowser.version}";
    inherit (pkgs.qutebrowser) version meta;
    paths = [ pkgs.qutebrowser ];
    postBuild = ''
      desktop=share/applications/org.qutebrowser.qutebrowser.desktop
      rm "$out/$desktop"
      sed 's|^Exec=qutebrowser|Exec=${pkgs.qutebrowser}/bin/qutebrowser|' \
        "${pkgs.qutebrowser}/$desktop" > "$out/$desktop"
    '';
  };
in
{
  options.features.home.qutebrowser.dataDir = lib.mkOption {
    type = lib.types.str;
    readOnly = true;
    default =
      if pkgs.stdenv.hostPlatform.isDarwin then
        "${config.home.homeDirectory}/Library/Application Support/qutebrowser"
      else
        "${config.xdg.dataHome}/qutebrowser";
    description = "Where qutebrowser keeps its profile: cookies, history and sign-ins.";
  };

  config.programs = {
    qutebrowser = {
      enable = true;
      package = lib.mkIf pkgs.stdenv.hostPlatform.isLinux qutebrowser;

      # Lets Sign in with Apple get past the email step; see the script's header
      greasemonkey = [
        (pkgs.writeText "apple-webauthn-capabilities.js" (
          builtins.readFile ./_apple-webauthn-capabilities.js
        ))
      ];

      # Ignore settings made via :set (autoconfig.yml); config lives here
      loadAutoconfig = false;

      extraConfig = ''
        c.statusbar.padding = {"bottom": 6, "left": 8, "right": 8, "top": 6}
        c.tabs.padding = {"bottom": 6, "left": 8, "right": 8, "top": 6}

        c.qt.args = (c.qt.args or []) + [
          "--site-per-process",
          "--disable-features=ProcessSharingWithDefaultSiteInstances",
          "--disable-background-timer-throttling",
          "--disable-backgrounding-occluded-windows"
        ]
        c.qt.workarounds.disable_accessibility = "always"
        c.qt.force_software_rendering = "chromium"
      '';

      keyBindings = {
        normal = lib.mkMerge [
          {
            ",M" = "hint links spawn mpv {hint-url}";
            ",m" = "spawn mpv {url}";
            ";M" = "hint --rapid links spawn mpv {hint-url}";
            "<Ctrl+Shift+i>" = "devtools";
            "xb" = "config-cycle statusbar.show always never";
            "er" = "spawn -u readability";
          }
          (withRbw {
            # Fill the login form: username, password, and the TOTP code
            # onto the clipboard for the next step
            "<Ctrl+l>" = rbw "login";
            # Pick from every match, even when one is an obvious fit
            ",pl" = rbw "--pick login";
            # Fill one field: the focused one, or the likeliest on the page
            ",pu" = rbw "username";
            ",pp" = rbw "password";
            ",pt" = rbw "totp";
            # Copy one field, cleared again after a while
            ",yu" = rbw "--copy username";
            ",yp" = rbw "--copy password";
            ",yt" = rbw "--copy totp";
          })
        ];

        insert = withRbw {
          "<Ctrl+l>" = rbw "login";
          "<Ctrl+t>" = rbw "totp";
        };

        passthrough = {
          "<Ctrl+x>" = "mode-leave";
        };
      };

      settings = {

        downloads.remove_finished = 300000;
        scrolling.smooth = true;
        statusbar.show = "in-mode";
        url.default_page = "https://search.brave.com/";

        auto_save = {
          session = true;
        };

        colors = {
          webpage = {
            bg = "light grey";
            darkmode = {
              algorithm = "lightness-cielab";
              enabled = true;
              policy.images = "never";
              threshold.background = 150;
            };
          };
        };

        content = {
          autoplay = false;
          cookies.accept = "no-3rdparty";
          fullscreen.window = false;
          geolocation = false;
          headers.user_agent = "Mozilla/5.0 ({os_info}) AppleWebKit/{webkit_version} (KHTML, like Gecko) {qt_key}/{qt_version} {upstream_browser_key}/{upstream_browser_version} Safari/{webkit_version}";
          tls = {
            certificate_errors = "block";
          };
        };

        tabs = {
          background = true;
          new_position.related = "last";
          pinned.frozen = false;
          title.format = "{index}: {current_title}";
        };

        window = {
          title_format = "qutebrowser";
        };
      };

      quickmarks = {
        yt = "https://youtube.com";
        htb = "https://app.hackthebox.eu/";
        thm = "https://tryhackme.com";
        nixpkgs = "https://search.nixos.org/packages";
        nix-tracker = "https://nixpk.gs/pr-tracker.html";
        github = "https://github.com/";
        amazon = "https://www.amazon.co.uk/";
      };

      searchEngines = {
        DEFAULT = "https://search.brave.com/search?q={}";
        aw = "https://wiki.archlinux.org/?search={}";
        google = "https://google.com/search?q={}";
        gtfo = "https://gtfobins.github.io/#{}";
      };

    };
  };
}
