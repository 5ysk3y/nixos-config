{
  description = "5ysk3y's Systems Flake";

  inputs = {
    # What every host builds against
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # The stable release, as pkgs-stable, for the odd package that needs
    # pinning to it
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-26.11";

    # Temporary: the last nixpkgs whose QtWebEngine (6.140.0) is cached for
    # aarch64-darwin. The macbook's qutebrowser takes its Qt/Python stack from
    # here, and syncthingtray comes from here whole. Remove with the
    # `qtwebengine` entry in
    # hosts/personal/macbook/overlays/overlay-entries.nix.
    nixpkgs-qtwebengine.url = "github:NixOS/nixpkgs/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6";

    nix-darwin.url = "github:nix-darwin/nix-darwin";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    mac-app-util = {
      url = "github:hraban/mac-app-util";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
        cl-nix-lite.inputs = {
          nixpkgs.follows = "nixpkgs";
          flake-parts.follows = "flake-parts";
          treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
        };
      };
    };

    # Disk partitioning at install time (nixos-anywhere / disko-install)
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    # sops-encrypted secrets, in a private repo: fetching it takes an SSH key
    # with access to it
    nix-secrets.url = "git+ssh://git@github.com/5ysk3y/nix-secrets.git?ref=main";
    nix-secrets.flake = false;

    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    import-tree.url = "github:denful/import-tree";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
    claude-code-nix.url = "github:sadjow/claude-code-nix";
    claude-code-nix.inputs.nixpkgs.follows = "nixpkgs";
    # Head branch of the unmerged claude-desktop init PR (nixpkgs PR 587988).
    # Only its package.nix is read, so the weekly lock bump follows the PR.
    # Remove once it merges: see features/apps/claude-desktop/_overlay-entries.nix.
    claude-desktop-pr = {
      url = "github:brudel/nixpkgs/claude-desktop";
      flake = false;
    };
    # Head branch of the unmerged qutebrowser FIDO2 PR (qutebrowser PR 8642),
    # built as qutebrowser's source, so the weekly lock bump follows the PR.
    # Remove once it merges: see features/core/system/overlays/_overlay-entries.nix.
    qutebrowser-fido2-pr = {
      url = "github:coderkun/qutebrowser/issue-8533-fido2-user-verification";
      flake = false;
    };
    dimland = {
      url = "github:keifufu/dimland";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    # Doom's core and modules, which the doomemacs feature copies into
    # ~/.config/emacs. Their store paths are part of the key that decides when
    # to run doom sync again, so an update reaches Emacs at the next switch.
    doomemacs.url = "github:doomemacs/core";
    doomemacs.flake = false;
    doomemacs-modules.url = "github:doomemacs/modules";
    doomemacs-modules.flake = false;

    # Built from source in features/desktop/waybar/_scripts/scroll-mpris; kept
    # as an input so the weekly flake.lock update tracks upstream.
    scroll-mpris.url = "github:BEST8OY/ScrollMPRIS";
    scroll-mpris.flake = false;

    # Themes the desktop and its apps from one base16 scheme (features/core/stylix)
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-darwin"
      ];
      # The only place top-level directories are named. Everything else is
      # discovered from here and referenced by name (config.flake.modules,
      # infra.hosts), so directories below these roots can move freely.
      imports = [
        (inputs.import-tree [
          ./flake-parts
          ./features
          ./profiles
        ])
        # Hosts: only hosts/<class>/<host>/default.nix registers a host; the
        # other .nix files there are NixOS/darwin/home modules.
        ((inputs.import-tree.match "/[^/]+/[^/]+/default\\.nix") ./hosts)
        ./pkgs
      ];
    };
}
