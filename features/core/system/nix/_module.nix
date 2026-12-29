{
  config,
  lib,
  pkgs,
  ...
}:

{
  options.features.system.homeCacheUrl = lib.mkOption {
    type = lib.types.str;
    default = "https://attic.home.arpa/home-cache";
    description = ''
      Where this machine reaches attic's cache. The servers use attic's own
      address (features/servers/server-base).
    '';
  };

  config.nix = {
    # Every host is built from this flake, so there are no channels to
    # keep. Without them NIX_PATH holds only nixpkgs=flake:nixpkgs, and
    # <nixpkgs> resolves through the flake registry.
    channel.enable = false;

    # Not on macOS. This hard-links identical files into /nix/store/.links,
    # and macOS can then receive the .links path for a running program rather
    # than its Nix store path. It reads the whole folder each time it
    # identifies that program, which took 32 seconds and froze apps that were
    # waiting on it.
    optimise = {
      automatic = pkgs.stdenv.hostPlatform.isLinux;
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
        config.features.system.homeCacheUrl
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
