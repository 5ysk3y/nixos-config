# The nixpkgs config (nixpkgsConfig) that hosts, the supplementary package
# sets and perSystem outputs all import nixpkgs with.
{ inputs, ... }:
let
  nixpkgsConfig = {
    allowUnfree = true;
  };
in
{
  _module.args.nixpkgsConfig = nixpkgsConfig;

  perSystem =
    { system, ... }:
    {
      _module.args.pkgs = import inputs.nixpkgs {
        inherit system;
        config = nixpkgsConfig;
      };
    };
}
