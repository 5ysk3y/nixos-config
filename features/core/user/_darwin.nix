# My account. Its login shell stays Apple's /bin/zsh: nix-darwin only sets
# the shell of accounts in users.knownUsers, which would hand it the whole
# account, UID included.
{ config, ... }:
{
  users.users.${config.infra.host.username}.home = config.infra.host.homeDirectory;

  system.primaryUser = config.infra.host.username;
}
