---
name: nixos-review
description: For top-down repository reviews (generalised or specific), diff reviews and a branch or pull request check. May also be used for tracking down bugs, wasted work and regressions across all the repo's hosts. Use when asked to conduct any sort of review, audit or sanity-check changes in ~/nixos-config or its worktrees, including flake.lock updates.
---

# Reviewing nixos-config

Read the `nixos-config` skill first for the layout and rules. A review here
answers three questions: which hosts does the change reach, what does it do
to each, and is anything wrong.

## 1. Find which hosts it reaches

Compare each host's toplevel derivation before and after. A host whose
`drvPath` is unchanged is not affected, which settles most questions about
scope without building anything.

```bash
base=$(git merge-base origin/main HEAD)
for h in gibson $(ls hosts/servers); do
  a=$(nix eval --raw "git+file://$PWD?rev=$base#nixosConfigurations.$h.config.system.build.toplevel.drvPath")
  b=$(nix eval --raw ".#nixosConfigurations.$h.config.system.build.toplevel.drvPath")
  [ "$a" = "$b" ] && echo "$h unchanged" || echo "$h changed"
done
```

Do the same for `darwinConfigurations.macbook`. To see why a feature
reaches a host, follow its name from `config.flake.modules` through
`profiles/` and each host's `default.nix`, `system.nix` and `home.nix`.

## 2. See what it does to each changed host

- On the weekly flake.lock PR, read the `nvd-summary` closure diffs that
  `ci-full-build.yml` posts for gibson and the macbook before building
  anything locally. No other PR gets one.
- Locally, build only when the closure matters, such as a flake.lock
  update or a package or overlay change, then diff with
  `nix run .#nvd-summary -- OLD NEW`, where OLD is the base build or
  `/run/current-system` on that host.
- Flag packages added or removed that the change doesn't explain, and
  rebuilds of large packages such as the kernel, NVIDIA driver or
  QtWebEngine that it didn't need to cause.

## 3. Look for bugs this repo is prone to

- A Linux-only option or package reaching the macbook, or a darwin-only
  one reaching a NixOS host.
- A feature added to a profile when one host uses it, or imported by one
  host when the whole profile needs it.
- A `nixpkgs.overlays` set in a Home Manager module, where
  `useGlobalPkgs` ignores it.
- A temporary overlay with missing audit metadata, or one whose tracked
  upstream fix has landed in the locked nixpkgs and can be removed.
- `lib.mkForce` covering a priority clash that has a real cause elsewhere.
- The same setting made in two places, so one silently wins.
- A sops secret referenced on a host that doesn't have it. The
  `nixos-minimal` servers have no sops-nix or Home Manager at all.
- A server change that assumes a local switch, when servers deploy only
  through `bootstrap/deploy.sh`.
- Anything secret or private about the setup in a public file.
- Code that repeats a problem listed in the skill's `hosts.md`, such as
  state that a suspend or hibernate wake resets on gibson.
- A module file that takes `{ inputs }:` imported by plain path instead of
  through `lib.modules.importApply`. This happens most after rebasing a
  branch across a change to how files get inputs.
- Integer arithmetic where a fraction is meant, such as `ms / 1000`.

For scripts, in whatever language:

- Whether the logic does what its comments and docstring claim, case by
  case, including the empty, missing and failed cases.
- Error paths: a failed command or API call taken as success, or a
  function whose exit status is that of its last test.
- Quoting and injection, wherever outside text reaches a shell, a
  command parser, JavaScript or a URL.

For anything that handles credentials or secrets:

- Whether a secret can reach the wrong place: another site (phishing
  lookalikes, plain http), the world-readable Nix store, a process's
  arguments, a log or the clipboard for longer than needed.
- Whether a Claude Code session can read it: compare the paths it lives
  at with the deny list in the Claude Code feature.
- Plaintext copies left by a tool's own login command, which the config
  meant to avoid.

For a flake.lock update, also check the overlay audit, and read the
upstream changes to anything on the hosts that broke before, such as
linux-zen, the NVIDIA driver, Hyprland and qutebrowser.

Confirm option and attribute names with the nixos MCP server where it is
available, rather than trusting them.

## Reporting

Sort findings by these levels, and keep to their meanings so that "no
bugs" says something definite:

- **Bug**: fails today, or under a condition the report names, such as a
  whole-number value or a missing monitor. Give the host it hits and how
  it fails.
- **Hardening**: nothing fails, but a mistake or an attacker gets further
  than they should, such as a secret a session can read.
- **Efficiency**: needless rebuilds, duplicate settings, dead code.

Keep style preferences out unless asked. Say which hosts were affected,
which checks ran and which files were read in full. Never call the
repository bug free: say what was covered and what was found there.
