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
  gateway = "192.168.1.1";
in
{
  imports = [
    "${modulesPath}/virtualisation/proxmox-lxc.nix"
  ];

  options.features.system.proxmoxLxcServer = {
    address = lib.mkOption {
      type = lib.types.str;
      example = "192.168.1.110";
      description = "Static LAN IPv4 address (/24) for eth0.";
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
      ];
      description = "LAN hosts allowed to reach sshd — the machines that run bootstrap/deploy.sh.";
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
        address = gateway;
        interface = "eth0";
      };
      nameservers = [ gateway ];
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
