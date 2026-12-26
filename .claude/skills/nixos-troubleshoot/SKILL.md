---
name: nixos-troubleshoot
description: Diagnose a problem on one of my machines built from nixos-config (gibson, macbook, attic, ca, thevault, webserver, webstandby), such as a failed service, a broken boot, a regression after a switch or flake.lock update, or a desktop, display, audio or wake issue. Use when something on these systems misbehaves or a build or switch fails.
---

# Troubleshooting my hosts

Read the `nixos-config` skill and its `hosts.md` first. Many problems on
these hosts have happened before, and `git log --grep` on the symptom often
finds the earlier fix.

## Work through it in this order

1. **Pin down what changed.** Most regressions follow a switch. List the
   system generations, then diff the last good one against the current
   one.

   ```bash
   ls -l /nix/var/nix/profiles/ | grep system-
   nix run .#nvd-summary -- /nix/var/nix/profiles/system-<good>-link /run/current-system
   ```

   If a flake.lock update came between them, see which inputs moved with
   `git log -p -- flake.lock` and look at nixpkgs, linux-zen, the NVIDIA
   driver and Hyprland first.

2. **Read the system's own account.** On NixOS, `systemctl --failed`,
   `systemctl --user --failed`, and `journalctl -b -p warning` for this
   boot, or `journalctl -b -1` for the boot before. Narrow down with
   `journalctl -u <unit>`. On the macbook, use `launchctl list` and the
   logs the relevant agent writes.

3. **Check the temporary fixes.** Overlays in `_overlay-entries.nix` files
   and pinned inputs are the usual suspects after an update. Check whether
   the upstream change an overlay tracks has merged, and whether it
   behaves differently from the pinned version.

4. **Search upstream.** Use the nixos MCP server for option and package
   details, and search nixpkgs and the relevant upstream issue trackers for
   the error text.

5. **Reproduce in an eval or build before switching.** A fix is ready
   when `nix eval` and, where it matters, `nix build` of the host succeed.
   Hand the switch to me.

## Things that make this harder here

- Commands run inside the Claude Code sandbox, which hides secrets and
  blocks some sockets. An error saying a socket isn't permitted or a path
  is denied comes from the sandbox, not the host.
- Don't read secret files, keyrings or anything under `/run/secrets` to
  check a theory. Ask for that to be checked instead if required.
- Waking from suspend or hibernate on gibson resets hardware state that
  services set at boot. When a problem appears only after a wake, look at
  the units ordered after the sleep targets in
  `hosts/personal/gibson/system.nix`.
- A backup whose `check` sits waiting on a lock usually has a stale lock
  left by a manual command, not a stuck job. A `restic-<name>` command
  piped into something that stops reading early, such as `head`, is
  killed by SIGPIPE before it can remove its lock. Compare the lock's PID
  (`restic-<name> list locks`, then `restic-<name> cat lock <id>`) with
  `ps`, then run `restic-<name> unlock`, which removes only locks it can
  prove stale. Never use `--remove-all` while a backup runs. Suggest
  `--no-lock` for read-only commands like `ls`, `find` and `snapshots`.
- The servers managed by the repo can't be inspected unless I give access, and
  they are never switched locally.

## Afterwards

Once the cause is found, propose adding it to the `nixos-config` skill's
`hosts.md` in the same change as the fix, so the next session on any
machine starts out knowing about it.
