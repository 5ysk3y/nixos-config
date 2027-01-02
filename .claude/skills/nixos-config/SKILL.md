---
name: nixos-config
description: How my nixos-config flake is laid out, wired and checked, and what each host is. Use for any work in ~/nixos-config or its worktrees, including adding, moving or changing a feature, profile, host, overlay or package, reviewing a diff or pull request, and evaluating or checking the flake before a commit.
---

# nixos-config

A flake-parts based flake for NixOS and nix-darwin hosts, wired with import-tree
in the dendritic pattern. The repo is public, so nothing secret or private about
the setup goes into it.

For what each host is and the problems each has had, read
[hosts.md](hosts.md).

## Layout

<!-- names: */ -->

| Path | Holds |
|---|---|
| `flake.nix` | Inputs, and the only place top-level directories are named |
| `flake-parts/` | Host registry (`infra.hosts`), platforms, exports, formatter |
| `hosts/<class>/<host>/default.nix` | Registers a host in `infra.hosts.<host>` |
| `hosts/<class>/<host>/{system,home}.nix` | Modules only that host uses |
| `features/<area>/<name>/` | One feature, published by name |
| `profiles/{system,home}/*.nix` | Named groups of features per kind of machine |
| `pkgs/` | Custom packages, such as `nvd-summary` and `nix-build-system` |
| `.githooks/` | pre-commit, commit-msg and pre-push hooks, with checks in `lib/`, and post-merge, which offers to deploy the servers when one isn't running what main builds |
| `.github/` | CI workflows, actions and scripts, Dependabot and gitleaks config, and the commit message template |
| `.claude/` | These notes |
| `bootstrap/` | Install checklists for gibson and the macbook, and `deploy.sh` with a script per server |

## Rules the checks enforce

- Never reference another file by a relative `../` path. Modules, profiles and
  hosts are reached by name through `config.flake.modules.<class>.<name>` and
  `config.infra.profiles.<class>.<name>`. The pre-commit hook and CI reject
  `../`.
- import-tree loads every `.nix` file except those under a `_` prefix. A
  feature's `default.nix` is a flake-parts module that publishes its
  `_`-prefixed modules, for example
  `flake.modules.homeManager.<name> = ./_module.nix;`.
- Name a feature's files after what they hold. `_module.nix` for a single
  module, otherwise `_home.nix`, `_nixos.nix`, `_darwin.nix`, and
  `_common.nix` for a base the system modules share.
- A feature every machine of a kind needs goes in a profile. A feature one
  host needs is imported from that host's `system.nix` or `home.nix`.
- Modules get no special arguments. The host's user, home directory, name
  and paths come from `config.infra.host`, set for the system and Home
  Manager alike in `flake-parts/hosts/registry.nix`, and `pkgs-stable` is a
  module argument the registry sets. A file that needs an input or this
  flake's own outputs starts with `{ inputs }:`, and whatever imports it
  passes them with `lib.modules.importApply ./file.nix { inherit inputs; }`,
  the pattern flake-parts documents for module files that need the
  flake's arguments. Imported by plain path, such a file fails to
  evaluate. That happens most after rebasing a branch made before the
  file took `{ inputs }:`, so run `nix flake check` after any rebase.
- Set `nixpkgs.overlays` at system level, never in a Home Manager module,
  as `home-manager.useGlobalPkgs = true` ignores it there.
- A temporary overlay lives in an `_overlay-entries.nix` as a `tracked`
  entry with audit metadata (`strategy`, `evalAttr`, `systems`,
  `evalHosts`, `trackingPRs`, `notes`). Read
  `overlay-entries.nix` in `hosts/personal/gibson/overlays/` for the convention
  before adding one. A temporary workaround that isn't an overlay, such as
  a setting in a feature's module, is tracked the same way with
  `trackingOnly = true` and no `overlay`.
- Secrets come from sops-nix and the private `nix-secrets` input. Never
  read, print or add secret values.

## Checking a change

Run these from the repo root, cheapest first.

```bash
nix fmt
nix eval --raw .#nixosConfigurations.gibson.config.system.build.toplevel.drvPath
nix eval --raw .#darwinConfigurations.macbook.config.system.build.toplevel.drvPath
nix flake check --no-write-lock-file --all-systems
```

In a local Claude Code session, run `nix-eval` in place of `nix eval`. It
takes the same arguments and works inside the Bash sandbox. Builds,
`nix flake check` and `nix fmt` need the nix-daemon, which the sandbox
blocks, so ask to run those outside it from the start.

`nix flake check` evaluates the NixOS hosts, servers included, but skips
darwin configurations, so evaluate the macbook separately whenever a
change can reach it. The other checks, such as statix and shellcheck,
run in `.githooks/pre-commit`, and most have a script under
`.githooks/lib/`.

When writing or changing a hook script:

- Git exports `GIT_DIR`, `GIT_INDEX_FILE` and similar variables to hooks.
  Unset them before running git on any other repository, such as a temp
  mirror. Otherwise the command acts on this repository, and a `git init`
  from a worktree writes `core.bare = true` to the config every checkout
  shares, breaking all of them.
- Test a hook by making a real commit from a worktree, with
  `git -c core.hooksPath="$PWD/.githooks" commit`, not only by running
  its script directly. `core.hooksPath` points at the main checkout's
  `.githooks/`, so a fix there only runs from a worktree once it's
  merged and pulled.

Never run `nixos-rebuild switch` or `darwin-rebuild switch`, and never
deploy a server. Switching and deploying are mine to do.

## Looking things up

When the nixos MCP server is available, use it to confirm NixOS, Home
Manager and nix-darwin option names and nixpkgs attribute names before
writing them, rather than writing them from memory. For the exact
behaviour of the pinned version, read the module source from the locked
input:

```bash
nix eval --raw --impure --expr '(builtins.getFlake (toString ./.)).inputs.home-manager.outPath'
```

## Keeping these notes current

These notes are how sessions on every machine, and in the cloud, share what
is known about this repo. When a session learns something durable, such as a
host quirk or the cause of a bug, add it here in the same change.

`.githooks/lib/notes.sh` finds the notes about anything a branch changes,
and explains the rules at the top. Deal with them before you hand work over,
even when I'll be the one to commit it, so my push doesn't have to stop and
ask. Stage the change and run `.githooks/lib/notes.sh check --cached`. The
commit hook runs the same check, and only lets a commit you make through
once it passes:

- Read each note it lists against the diff it gives. Correct what's no
  longer true, and only then run the `checked` command it prints. A note
  that still holds needs no edit and no commit.
- Name the file a note is about in backticks, as narrowly as you can. That
  link is what brings the note back when the file changes.
- Write "tracked as" and the entry's id in a note about a temporary
  workaround, so it has to go when the workaround does.
- Don't repeat what the code or its comments say. Keep the reasons, the
  history and what can't be seen from the repo.
