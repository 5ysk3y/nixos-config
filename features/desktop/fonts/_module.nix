{
  pkgs,
  ...
}:
{
  fonts.packages = with pkgs; [
    nerd-fonts.symbols-only
    hack-font
    noto-fonts
    noto-fonts-color-emoji
    tamzen
    font-awesome # the muted speaker in Waybar, which the Nerd Font lacks
    # Design work and the text in my OBS scenes, which are kept in Syncthing
    (google-fonts.override { fonts = [ "Silkscreen" ]; })
  ];
}
