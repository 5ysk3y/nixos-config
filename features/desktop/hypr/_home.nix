{ config, ... }:
{
  imports = [
    ./_hyprland.nix
    ./_hypridle.nix
    ./_keep-awake.nix
    ./_hyprlock.nix
    ./_portal.nix
  ];

  # Wallpapers for hyprlock and mpvpaper, kept in Syncthing
  xdg.configFile."Wallpapers" = {
    source = config.lib.file.mkOutOfStoreSymlink "${config.infra.host.syncthingPath}/Files/nix/Wallpapers";
  };
}
