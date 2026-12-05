{
  config,
  inputs,
  infraLib,
  ...
}:
let
  inherit (config.infra) hosts;

  mkDarwinHost =
    host:
    inputs.nix-darwin.lib.darwinSystem {
      specialArgs = infraLib.hostSpecialArgs host;

      modules =
        host.systemProfiles
        ++ host.modules
        ++ [
          (infraLib.hostModule host)
          inputs.sops-nix.darwinModules.sops
        ]
        ++ infraLib.mkHomeManagerModule {
          platformModule = inputs.home-manager.darwinModules.home-manager;
          inherit host;
        };
    };

  darwinHosts = infraLib.filterHosts "darwin" hosts;
in
{
  flake.darwinConfigurations = infraLib.mapHosts mkDarwinHost darwinHosts;
}
