{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.features.system.sddm;

  sddm-astronaut = pkgs.sddm-astronaut.override (
    lib.optionalAttrs (cfg.theme != null) { embeddedTheme = cfg.theme; }
    // lib.optionalAttrs (cfg.themeConfig != { }) { inherit (cfg) themeConfig; }
  );
in
{
  options.features.system.sddm = {
    theme = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "sddm-astronaut-theme package variant to build; null defers to the package's own default.";
    };
    themeConfig = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Attrset of sddm-astronaut-theme config.conf key/value overrides (e.g. HeaderTextColor, Background), passed through to the package's themeConfig override.";
    };
    kwinOutputConfig = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Path to a host-specific kwinoutputconfig.json pinning the greeter's monitor layout; null leaves kwin's auto-detected default (clones to all outputs).";
    };
  };
  config = {
    environment.systemPackages = [ sddm-astronaut ];
    # The theme ships its fonts (e.g. KogniGear for cyberpunk) in the
    # package's share/fonts; fontconfig only reads fonts.packages, so without
    # this the greeter falls back to a default font
    fonts.packages = [ sddm-astronaut ];
    services.displayManager.sddm = {
      enable = true;
      wayland = {
        enable = true;
        compositor = "kwin";
      };
      extraPackages = with pkgs; [ kdePackages.qtmultimedia ];
      theme = "sddm-astronaut-theme";
    };
    # tmpfiles reads % as a specifier and \ as an escape in the file's
    # contents, so both are doubled to reach the file as written
    systemd.tmpfiles.rules = lib.optionals (cfg.kwinOutputConfig != null) [
      "f+ /var/lib/sddm/.config/kwinoutputconfig.json 644 sddm sddm - ${
        lib.replaceStrings [ "%" "\\" ] [ "%%" "\\\\" ] (
          builtins.toJSON (builtins.fromJSON (builtins.readFile cfg.kwinOutputConfig))
        )
      }"
    ];
  };
}
