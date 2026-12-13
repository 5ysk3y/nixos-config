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
      # GameMode blocks the screensaver for as long as any client has it on,
      # and launchers such as Battle.net turn it on just by running. The
      # compositor blocks idle for a fullscreen game instead.
      settings.general.inhibit_screensaver = 0;
    };
  };
}
