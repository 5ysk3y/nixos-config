# Shared baseline for NixOS servers running as unprivileged Proxmox LXCs,
# deployed remotely over the LAN with bootstrap/deploy.sh (root SSH,
# key-only). Each host sets its own address; everything else is common.
{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}:
let
  cfg = config.features.system.proxmoxLxcServer;
  # The router is .1 on every VLAN, so a host's gateway follows from its
  # address: 192.168.20.110 gives 192.168.20.1.
  subnetGateway =
    address: lib.concatStringsSep "." (lib.take 3 (lib.splitString "." address) ++ [ "1" ]);
in
{
  imports = [
    "${modulesPath}/virtualisation/proxmox-lxc.nix"
  ];

  options.features.system.proxmoxLxcServer = {
    address = lib.mkOption {
      type = lib.types.str;
      example = "192.168.20.110";
      description = "Static IPv4 address (/24) for eth0, in the subnet of the VLAN the container is tagged into.";
    };
    gateway = lib.mkOption {
      type = lib.types.str;
      default = subnetGateway cfg.address;
      defaultText = lib.literalMD "`.1` in the subnet of `address`";
      description = "Default gateway for eth0: the router's address on the container's VLAN.";
    };
    nameservers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "192.168.1.1" ];
      description = ''
        DNS servers. AdGuard on the router answers on 192.168.1.1 only, and
        every VLAN reaches it there, so this doesn't follow the gateway.
      '';
    };
    rootAuthorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = config.features.system.sshKeys.yubikeys;
      defaultText = lib.literalExpression "config.features.system.sshKeys.yubikeys";
      description = "Keys allowed to SSH in as root: what bootstrap/deploy.sh connects with.";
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
    features.system.firewallAllowlist."22" = cfg.sshAllowedSources;

    services.resolved.enable = true;

    proxmoxLXC = {
      manageNetwork = false;
      privileged = false;
      manageHostName = true;
    };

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

    users.users.root.openssh.authorizedKeys.keys = cfg.rootAuthorizedKeys;

    environment.systemPackages = with pkgs; [
      vim
      git
      curl
      wget
      openssl
    ];
  };
}
