{
  config,
  lib,
  pkgs,
  ...
}:
{
  home = {
    inherit (config.infra.host) username homeDirectory;

    packages = with pkgs; [
      bat
    ];

    sessionVariables = {
      GIT_AUTO_FETCH_INTERVAL = 1200;
      NIXOS_CONFIG = config.infra.host.configDir;
    };

    # On the macbook, the Syncthing folder lives in iCloud Drive
    file."Sync" = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
      source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/Library/Mobile Documents/com~apple~CloudDocs/Sync/";
    };
  };

  programs.home-manager.enable = true;
}
