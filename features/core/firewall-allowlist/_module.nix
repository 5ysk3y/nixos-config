# Source-restricted allow rules. The NixOS iptables firewall has no
# per-source option, so features that serve a port to specific LAN hosts
# declare it here and the rules are generated once:
#
#   features.system.firewallAllowlist."8080" = [ "192.168.20.5" ];
#   features.system.firewallAllowlistUDP."53" = [ "192.168.20.1" ];
#
# Import by name (config.flake.modules.nixos.firewall-allowlist) from the
# features that use it. No matching -D rules are needed: firewall start and
# reload flush the nixos-fw chain, and stop unhooks it from INPUT.
{ config, lib, ... }:
let
  tcp = config.features.system.firewallAllowlist;
  udp = config.features.system.firewallAllowlistUDP;
  rule =
    proto: port: ip:
    "iptables -A nixos-fw -p ${proto} -s ${ip} --dport ${port} -j ACCEPT\n";
  rules =
    proto: allowlist:
    lib.concatStrings (
      lib.mapAttrsToList (
        port: sources: lib.concatMapStrings (rule proto port) (lib.unique sources)
      ) allowlist
    );
in
{
  options.features.system = {
    firewallAllowlist = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        "8080" = [
          "192.168.20.5"
          "192.168.20.7"
        ];
      };
      description = ''
        TCP port (as a string) to the IPv4 source addresses allowed to reach
        it. Lists for the same port set by different modules are merged.
      '';
    };
    firewallAllowlistUDP = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        "53" = [ "192.168.20.1" ];
      };
      description = "The same as firewallAllowlist, for UDP ports.";
    };
  };

  config = lib.mkIf (tcp != { } || udp != { }) {
    networking.firewall.extraCommands = rules "tcp" tcp + rules "udp" udp;
  };
}
