{
  lib,
  config,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkMerge
    mkOption
    types
    mapAttrs
    filterAttrs
    optionalAttrs
    nameValuePair
    ;

  topology = import ./_topology.nix;

  cfg = config.features.home.syncthing;

  enabledFolders = filterAttrs (_: f: f.enable) cfg.folders;

  allPeerNames = lib.unique (lib.concatLists (lib.mapAttrsToList (_: f: f.peers) enabledFolders));

  peerDevices = mapAttrs (
    _: dev:
    {
      inherit (dev) id autoAcceptFolders introducer;
    }
    // optionalAttrs (dev ? addresses) {
      inherit (dev) addresses;
    }
  ) (filterAttrs (name: _: builtins.elem name allPeerNames) topology.devices);

  renderedFolders = lib.mapAttrs' (
    folderName: folderCfg:
    let
      topoFolder =
        topology.folders.${folderName}
          or (throw "Syncthing folder '${folderName}' not found in shared topology");

      missingPeers = builtins.filter (peer: !(topology.devices ? ${peer})) folderCfg.peers;
    in
    if missingPeers != [ ] then
      throw "Syncthing folder '${folderName}' on host '${config.infra.host.hostname}' references unknown peer(s): ${builtins.concatStringsSep ", " missingPeers}"
    else
      nameValuePair folderCfg.path {
        inherit (topoFolder) id label;
        inherit (folderCfg) path type;
        devices = folderCfg.peers;
      }
  ) enabledFolders;
in
{
  imports = [ ./_linux-bootstrap.nix ];

  options.features.home.syncthing = {
    enable = mkEnableOption "Declarative Syncthing";

    folders = mkOption {
      type = types.attrsOf (
        types.submodule (
          { name, ... }:
          {
            options = {
              enable = mkEnableOption "Syncthing folder ${name}" // {
                default = true;
              };

              path = mkOption {
                type = types.str;
                description = "Local path for Syncthing folder ${name}.";
              };

              type = mkOption {
                type = types.enum [
                  "sendreceive"
                  "receiveonly"
                  "sendonly"
                  "receiveencrypted"
                ];
                default = "sendreceive";
              };

              peers = mkOption {
                type = types.listOf types.str;
                default = [ ];
                description = "Device names from shared topology that this host shares folder ${name} with.";
              };

              bootstrap = {
                enable = mkOption {
                  type = types.bool;
                  default = false;
                };

                markerFile = mkOption {
                  type = types.str;
                  default = "${config.xdg.stateHome}/syncthing-bootstrap/${name}.ready";
                };
              };
            };
          }
        )
      );
      default = { };
    };
  };

  config = mkIf cfg.enable (mkMerge [
    {
      assertions = [
        {
          assertion = topology.devices ? ${config.infra.host.hostname};
          message = "Syncthing: this host, '${config.infra.host.hostname}', isn't a device in _topology.nix.";
        }
      ];

      home.packages = [ pkgs.syncthing ];

      # This machine's device identity, and the GUI password
      sops.secrets = {
        "services/syncthing/pass" = { };

        syncthing-cert = {
          format = "binary";
          sopsFile = "${config.infra.host.secretsPath}/secrets/${config.infra.host.hostname}/syncthing.cert";
        };

        syncthing-key = {
          format = "binary";
          sopsFile = "${config.infra.host.secretsPath}/secrets/${config.infra.host.hostname}/syncthing.key";
        };
      };

      services.syncthing = {
        enable = true;

        cert = config.sops.secrets."syncthing-cert".path;
        key = config.sops.secrets."syncthing-key".path;

        guiCredentials = {
          inherit (config.infra.host) username;
          passwordFile = config.sops.secrets."services/syncthing/pass".path;
        };

        # The bootstrap (_linux-bootstrap.nix) reads this too
        guiAddress = "127.0.0.1:8384";

        overrideFolders = true;
        overrideDevices = false;

        settings = {
          options = {
            urAccepted = -1;
            relaysEnabled = false;
            localAnnounceEnabled = true;
            globalAnnounceEnabled = false;
          };

          # No `gui` section here. Home Manager sends each settings section
          # with a PUT, and a PUT of gui settings without a password replaces
          # the one guiCredentials has just set. GUI TLS and the dark theme are
          # kept in each machine's config.xml instead.

          devices = peerDevices;
          folders = renderedFolders;
        };
      };
    }

    (mkIf
      (
        !pkgs.stdenv.hostPlatform.isLinux
        && builtins.any (f: f.bootstrap.enable) (builtins.attrValues enabledFolders)
      )
      {
        assertions = [
          {
            assertion = false;
            message = "Syncthing bootstrap is enabled for this host, but only the Linux bootstrap helper exists currently.";
          }
        ];
      }
    )
  ]);
}
