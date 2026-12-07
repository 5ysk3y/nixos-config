# sops-nix's settings for Home Manager. Each feature declares the secrets
# it uses.
{ config, pkgs, ... }:
{
  imports = [ ./_common.nix ];

  home.packages = with pkgs; [
    sops
    age
    age-plugin-yubikey
    yubikey-manager
  ];

  # So the sops command line uses the same key as sops-nix. Without it,
  # sops looks in the user config directory (~/.config/sops/age/keys.txt
  # on Linux), but gibson's key is /var/lib/age/keys.txt. The server
  # scripts in bootstrap/deploy.sh decrypt with it.
  home.sessionVariables.SOPS_AGE_KEY_FILE = config.infra.host.age.keyFile;
}
