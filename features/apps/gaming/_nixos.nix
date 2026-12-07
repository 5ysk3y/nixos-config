{ inputs }:
{ config, ... }:
{
  # The home module installs pkgs.xivlauncher-rb and pkgs.game-cleanup,
  # which this repo's own overlay provides. Applied here, at system level,
  # because with home-manager.useGlobalPkgs an overlay set in a Home Manager
  # module has no effect.
  nixpkgs.overlays = [ inputs.self.overlays.default ];

  hardware.xone.enable = true;

  users.users.${config.infra.host.username}.extraGroups = [ "gamemode" ];

  programs = {
    dconf.enable = true;
    gamescope.enable = true;
    steam.enable = true;

    gamemode = {
      enable = true;
      enableRenice = true;
    };
  };
}
