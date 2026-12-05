{
  config,
  lib,
  inputs,
  infraLib,
  ...
}:
let
  inherit (config.infra) hosts;

  mkNixosHost =
    host:
    let
      # kind = "nixos-minimal" hosts get neither sops-nix nor Home Manager
      # (see the `kind` option in flake-parts/hosts/registry.nix).
      hasSecretsAndHome = host.kind == "nixos";
    in
    inputs.nixpkgs.lib.nixosSystem {
      specialArgs = infraLib.hostSpecialArgs host;

      modules =
        host.systemProfiles
        ++ host.modules
        ++ [ (infraLib.hostModule host) ]
        ++ lib.optionals hasSecretsAndHome [
          inputs.sops-nix.nixosModules.sops
        ]
        ++ lib.optionals hasSecretsAndHome (
          infraLib.mkHomeManagerModule {
            platformModule = inputs.home-manager.nixosModules.home-manager;
            inherit host;
          }
        );
    };

  nixosHosts = infraLib.filterHosts [ "nixos" "nixos-minimal" ] hosts;
in
{
  flake.nixosConfigurations = infraLib.mapHosts mkNixosHost nixosHosts;
}
