# nixos-config

<!-- names: hosts/personal/* hosts/servers/* -->

My flake for NixOS and nix-darwin hosts: `gibson` (NixOS desktop),
`macbook` (nix-darwin), and the NixOS servers `attic`, `ca`, `thevault`
and `webstandby` (Proxmox LXCs) and `webserver` (a Raspberry Pi 5). The
repo is public, so never commit secrets or private details about the setup.

Skills in `.claude/skills` hold what to know about this repo, and load
when a task calls for them:

- `nixos-config`: layout, conventions and checks, with each host's history
  in `hosts.md`
- `nixos-review`: top-down repository reviews, diff reviews and branch or pull
  request across hosts
- `nixos-troubleshoot`: diagnosing a problem on one of the hosts

Never run `nixos-rebuild switch` or `darwin-rebuild switch`, and never
deploy a server. If required, request it to be handled manually.

When a session learns something durable about the repo or a host, add it to
those skills in the same change, as what one machine's memory holds doesn't
reach the others. A change can also leave these notes behind, so check them
before handing work over, whoever commits it. The `nixos-config` skill says
how. If an edit to them is blocked, ask me straight away.

Before proposing or building anything here, work out how I'd use it day to
day, and judge the design by that rather than by whether it works once:

- Go through the ordinary cases as well as the failures: nothing needs
  doing, two branches touch the same thing, a rebase, the other machine, a
  merge. Count what each one costs me in commits, prompts and waiting.
- Look for a simpler or established way first, and tell me the weak points
  and what you rejected before I agree to it, not after.
- Try it through the real workflow before calling it done, and say plainly
  what you couldn't test.
