{
  lib,
  pkgs,
  ...
}:

{
  nix = {
    # Every host is built from this flake, so there are no channels to
    # keep. Without them NIX_PATH holds only nixpkgs=flake:nixpkgs, and
    # <nixpkgs> resolves through the flake registry.
    channel.enable = false;

    optimise = {
      automatic = true;
    };

    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      # Added to cache.nixos.org and its key, which NixOS and nix-darwin
      # list by default
      substituters = [
        "https://nix-community.cachix.org"
        "https://attic.home.arpa/home-cache"
      ];
      trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        "home-cache:E1OhBtGAhOkDjZortT+YYKTyNZ5/gPCcaQ/ryGKUPdU="
      ];
      download-buffer-size = 1000000000;
      max-jobs = lib.mkDefault "auto";
    };

    gc = {
      automatic = true;
      dates = lib.mkIf pkgs.stdenv.hostPlatform.isLinux "weekly";
      persistent = lib.mkIf pkgs.stdenv.hostPlatform.isLinux true;
      options = "--delete-older-than 7d";
    };
  };
}
