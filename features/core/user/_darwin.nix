# My account
{ config, pkgs, ... }:
{
  users.users.${config.infra.host.username} = {
    home = config.infra.host.homeDirectory;
    shell = pkgs.zsh;
  };

  system.primaryUser = config.infra.host.username;
}
