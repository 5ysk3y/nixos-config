{ config, pkgs, ... }:
{
  programs = {
    ghostty = {
      enable = true;
      package = if pkgs.stdenv.hostPlatform.isDarwin then pkgs.ghostty-bin else pkgs.ghostty;
      installVimSyntax = true;
      settings = {
        macos-option-as-alt = "left";
        auto-update = "off";
        # Where a window opened from the Dock starts. New tabs and splits
        # still open in the folder of the one they came from.
        working-directory = config.infra.host.configDir;
      };
    };
  };
}
