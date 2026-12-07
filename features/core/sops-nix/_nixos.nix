# The age key at config.infra.host.age.keyFile is readable by root and the sops group
# only, and I'm in that group so sops can decrypt as me.
{ config, ... }:
{
  imports = [ ./_common.nix ];

  users = {
    groups.sops = { };
    users.${config.infra.host.username}.extraGroups = [ "sops" ];
  };

  systemd.tmpfiles.rules = [
    "d ${dirOf config.infra.host.age.keyFile} 0750 root sops - -"
    "f ${config.infra.host.age.keyFile} 0640 root sops - -"
  ];
}
