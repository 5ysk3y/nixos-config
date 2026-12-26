# NixOS Configuration
[![Nix CI — Checks](https://github.com/5ysk3y/nixos-config/actions/workflows/ci-checks.yml/badge.svg)](https://github.com/5ysk3y/nixos-config/actions/workflows/ci-checks.yml)
[![Nix CI — Full Build](https://github.com/5ysk3y/nixos-config/actions/workflows/ci-full-build.yml/badge.svg)](https://github.com/5ysk3y/nixos-config/actions/workflows/ci-full-build.yml)

Welcome to my NixOS config repo.

This contains a personal Nix flake for managing both NixOS and macOS (nix-darwin) system types, and any server builds I may wish to add.

![screenshot](screenshot.jpeg)

The repo is public as a rebuild reference for myself, and in case anything here is useful to someone else stumbling across it. It won't work out of the box for anyone — it's built around my hardware, with anything sensitive locked behind YubiKey, and a private secrets repo. Third-party PRs won't be taken, but feel free to use any code in the repo as you see fit in your own Nix-based projects!

---

## Hosts

| Host | Platform | System | Type | Description |
|---|---|---|---|---|
| `gibson` | NixOS | x86_64-linux | Personal | Main NixOS PC |
| `macbook` | nix-darwin | aarch64-darwin | Personal | M2 MacBook Air |
| `attic` | NixOS | x86_64-linux | Server | Attic Cache under Proxmox PCT |
| `ca` | NixOS | x86_64-linux | Server | Step-CA under Proxmox PCT |
| `theVault` | NixOS | x86_64-linux | Server | Vaultwarden under Proxmox PCT |
| `webServer` | NixOS | aarch64-linux | Server | NGINX and Unbound on a Raspberry Pi 5 |
| `webStandby` | NixOS | x86_64-linux | Server | NGINX under Proxmox PCT |

---

## Structure

```
.
├── flake.nix                  # Entrypoint — flake-parts + import-tree; the only file naming top-level dirs
├── flake-parts/               # Flake-parts modules (host registry, platforms, exports, formatter)
├── hosts/
│   ├── personal/<host>/       # default.nix registers the host; system/home/overlays alongside it
│   ├── servers/<host>/        # Same, for servers
│   └── images/<image>/        # Installer, and staging images for new LXCs and Pis (nixosConfigurations, not hosts)
├── features/                  # Feature modules — home and system, published by name
│   ├── core/                  # Shared foundations: nix, locale, secrets, shell, git, theming, Tailscale
│   ├── desktop/               # The desktop: Hyprland, Waybar, SDDM, notifications; macOS settings
│   ├── apps/                  # Applications: editors, browser, terminals, media, gaming
│   ├── services/              # Background services and VMs: attic push, Syncthing, backups
│   ├── servers/               # Servers: the shared, LXC and Pi baselines, and roles (attic, step-ca, Vaultwarden, web proxy, DNS)
│   └── hardware/              # Hardware support: NVIDIA, SteelSeries mice
├── profiles/                  # Profile compositions — named groups of features per host class
├── pkgs/                      # Custom packages
└── bootstrap/
    ├── README.md              # Install checklists for the personal hosts (gibson, macbook)
    ├── deploy.sh              # Deploys the server hosts
    └── servers/               # What deploy.sh does differently for each server, such as its secrets
```

The config follows the [dendritic pattern](https://saylesss88.github.io/flakes/dendritic_flake_parts.html) — features are small, self-contained modules composed into hosts via profiles rather than monolithic per-host config files. Nothing references another directory by path (`../`); modules, profiles and hosts are referenced by name, so directories can be moved without breaking the wiring (enforced by a check in CI and the pre-commit hook). [flake-parts](https://github.com/hercules-ci/flake-parts) and [import-tree](https://github.com/denful/import-tree) handle the wiring.

Inside a feature, files starting with `_` are its modules (import-tree skips them; the feature's `default.nix` publishes them). A feature that publishes one module, or one file for several classes, calls it `_module.nix`. A feature with a module per class names each one after its class: `_home.nix`, `_nixos.nix` and `_darwin.nix`, plus `_common.nix` for a base the system modules share. A directory that publishes several unrelated modules (`features/core/home`) names each file after its module.

Profiles group the features that a kind of machine shares. A feature only one host uses is imported by that host's own `system.nix` or `home.nix` instead (NVIDIA and backups on gibson, the linux-builder and Wireshark on the macbook, each server's role).

| Host | System profiles | Home profiles |
|---|---|---|
| `gibson` | `base`, `personal`, `desktop` | `common`, `personal`, `desktop` |
| `macbook` | `base`, `personal`, `desktop` | `common`, `personal`, `darwin` |
| `attic`, `ca`, `theVault`, `webStandby` | `base`, `lxc-server` | none (no Home Manager) |
| `webServer` | `base`, `pi-server` | none (no Home Manager) |

---

## Secrets

Nothing sensitive lives here. Secrets are managed via [sops-nix](https://github.com/Mic92/sops-nix) + `age`, sourced from a private `nix-secrets` repo. The age identity is encrypted to a YubiKey (PIV, via `age-plugin-yubikey`), which is also the root of trust for SSH and GPG. Installing a personal host involves placing a decrypted age key so it can be used in conjunction with upstream tools (nixos-anywhere, disko, restic) — see [`bootstrap/README.md`](bootstrap/README.md).

---

## Rebuilds

```sh
# NixOS
sudo nixos-rebuild switch --flake ~/nixos-config#gibson

# macOS (activation must run as root)
sudo darwin-rebuild switch --flake ~/nixos-config#macbook
```

---

## A 📝 on AI use
In the event that it isn't obvious: AI collaboration (Claude, Anthropic) shows up in a few places in this repo and I want to make a point of outlining exactly _how_ it is used:

- **Design** — architectural **review** during major restructures (e.g. dendritic pattern migration)
- **Debugging** — root-cause issue analysis, i.e. kernel regressions, CI pipeline races, and other edge cases where my own investigations yield nothing useful
- **CI/CD** — aiding maintenance of consistently hardened pipeline integrations and workflow fixes, if necessary
- **Tooling** — a local `commit-msg` shell function drafts templated commit messages via Claude, based on staged changes, which is why it may appear as a co-author on commits

To be clear: AI is used as a tool to do some of the more boilerplate/mundane bits, e.g. adding inline comments and explanations and reviewing code changes, under my guidance; all AI input, in whatever capacity, is checked and double-checked by myself-- a real-life actual human bean (not a typo)-- before it is committed back to the repo.

---

## References

- [sops-nix](https://github.com/Mic92/sops-nix)
- [nix-darwin](https://github.com/nix-darwin/nix-darwin)
- [home-manager](https://github.com/nix-community/home-manager)
- [flake-parts](https://github.com/hercules-ci/flake-parts)
- [disko](https://github.com/nix-community/disko)
- [age-plugin-yubikey](https://github.com/str4d/age-plugin-yubikey)
