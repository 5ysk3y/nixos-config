# Home configuration for the Linux desktop
{ config, ... }:
{
  infra.profiles.homeManager.desktop.imports = with config.flake.modules.homeManager; [
    claude-desktop
    dimland
    fuzzel
    gaming
    hypr
    kitty
    mako
    obs-studio
    playerctld
    waybar
  ];
}
