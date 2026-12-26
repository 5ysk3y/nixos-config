# Shared baseline for the NixOS servers: a static address on eth0, sshd for
# the deploy hosts only, and garbage collection sized for small disks. Each
# host sets its own address; everything else is common.
#
# The servers are deployed over the LAN from a machine with nix-secrets
# access (root SSH, key-only):
#   bootstrap/deploy.sh <host>
# Never `switch` on one locally: it can't fetch the private nix-secrets
# input, so it can't evaluate this flake. They have no age key or sops-nix
# either, so bootstrap/servers/<host>.sh delivers any secrets as root-only
# files outside the Nix store.
{
  config,
  lib,
  options,
  pkgs,
  ...
}:
let
  cfg = config.features.servers.base;
  # The router is .1 on every VLAN, so a host's gateway follows from its
  # address: 192.168.20.110 gives 192.168.20.1.
  subnetGateway =
    address: lib.concatStringsSep "." (lib.take 3 (lib.splitString "." address) ++ [ "1" ]);
in
{
  options.features.servers.base = {
    address = lib.mkOption {
      type = lib.types.str;
      example = "192.168.20.110";
      description = "Static IPv4 address (/24) for eth0, in the subnet of the host's VLAN.";
    };
    gateway = lib.mkOption {
      type = lib.types.str;
      default = subnetGateway cfg.address;
      defaultText = lib.literalMD "`.1` in the subnet of `address`";
      description = "Default gateway for eth0: the router's address on the host's VLAN.";
    };
    nameservers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "192.168.1.1" ];
      description = ''
        DNS servers. AdGuard on the router answers on 192.168.1.1 only, and
        every VLAN reaches it there, so this doesn't follow the gateway.
      '';
    };
    sshAllowedSources = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "192.168.1.100"
        "192.168.1.113"
        "10.6.0.4"
      ];
      description = "Hosts allowed to reach sshd: the machines that run bootstrap/deploy.sh, including the MacBook over the VPN.";
    };
  };

  config = {
    networking = {
      useDHCP = false;
      interfaces.eth0.ipv4.addresses = [
        {
          inherit (cfg) address;
          prefixLength = 24;
        }
      ];
      defaultGateway = {
        address = cfg.gateway;
        interface = "eth0";
      };
      inherit (cfg) nameservers;
    };

    # SSH is not opened on the firewall generally (openFirewall = false
    # below); only the allowlisted deploy hosts get through.
    features.system = {
      firewallAllowlist."22" = cfg.sshAllowedSources;
    }
    # attic.home.arpa is haproxy on the router, which the servers' VLANs
    # can't reach, so they go to attic itself. Plain HTTP is fine, as Nix
    # checks the cache's signatures. The staging images don't import
    # nix-settings, so they don't have the option.
    // lib.optionalAttrs (options.features.system ? homeCacheUrl) {
      homeCacheUrl = "http://192.168.20.110:8080/home-cache";
    };

    # The servers have small disks, and a deploy after a nixpkgs update
    # copies a whole new system (over 1 GiB) next to the running one. The
    # desktops' weekly collection, which keeps a week of generations, can
    # leave too little room for that. A server is rebuilt from git, so a
    # rollback older than a few days is a deploy of an older commit.
    nix = {
      gc = {
        dates = lib.mkForce "daily";
        options = lib.mkForce "--delete-older-than 3d";
      };
      # Nix also collects unused paths by itself when free space drops
      # below min-free, while building and while receiving paths from a
      # deploy, until max-free is free again
      settings = {
        min-free = 1024 * 1024 * 1024;
        max-free = 3 * 1024 * 1024 * 1024;
      };
    };

    services.resolved.enable = true;

    services.openssh = {
      enable = true;
      authorizedKeysInHomedir = false;
      openFirewall = false;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "prohibit-password";
        # Hybrid post-quantum key exchanges only (see the client's list in
        # features/core/home/_ssh.nix)
        KexAlgorithms = [
          "mlkem768x25519-sha256"
          "sntrup761x25519-sha512"
          "sntrup761x25519-sha512@openssh.com"
        ];
      };
    };

    # What bootstrap/deploy.sh connects with
    users.users.root.openssh.authorizedKeys.keys = config.features.system.sshKeys.yubikeys;

    environment.systemPackages = with pkgs; [
      vim
      git
      curl
      wget
      openssl
    ];
  };
}
