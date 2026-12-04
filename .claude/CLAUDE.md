# nixos-config

My flake for NixOS and nix-darwin hosts: `gibson` (NixOS desktop),
`macbook` (nix-darwin), and `attic` and `thevault` (NixOS LXC servers).
The repo is public, so never commit secrets or private details about the
setup.

Skills in `.claude/skills` hold what to know about this repo, and load
when a task calls for them:

- `nixos-config`: layout, conventions, checks, and each host's history reside in
  `hosts.md`
- `nixos-review`: top-down repository reviews, diff reviews and branch or pull
  request across hosts
- `nixos-troubleshoot`: diagnosing a problem on one of the hosts

Never run `nixos-rebuild switch` or `darwin-rebuild switch`, and never
deploy a server. If required, request it to be handled manually.

When a session learns something durable about the repo or a host, propose
adding it to those skills, as memory on one machines learnings don't reach the
others.
