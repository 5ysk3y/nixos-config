# Hosts

<!-- names: hosts/personal/* hosts/servers/* .github/workflows/* -->

The attribute name is what goes after `#` in a flake reference, for
example `.#nixosConfigurations.thevault`. Each host's `default.nix`, in
`hosts/<class>/<host>/`, gives its kind, system and profiles. A
`nixos-minimal` host, which every server is, gets neither sops-nix nor
Home Manager.

Each section lists the problems a host has had, taken from past fix
commits. Search `git log --grep` for the details before re-debugging one.

## gibson

My main desktop PC.

- linux-zen kernel (`hosts/personal/gibson/hardware-configuration.nix`),
  NVIDIA on the production driver branch (`features/hardware/nvidia`),
  SteelSeries mouse, a BenQ EX2780Q as the main monitor, and BenQ GL2460
  and Ancor VG248 side monitors.
- Disk is LUKS2, then LVM, with a swap volume that also holds the
  hibernation image (`hosts/personal/gibson/disko.nix`). The games disk is
  optional at boot.
- Hyprland desktop with HDR. The lighting is in
  `hosts/personal/gibson/rgb.nix` and the speakers' tuning in
  `hosts/personal/gibson/speakers.nix`.
- A new `home.sessionVariables` entry only reaches terminals after a fresh
  login. Hyprland's startup copies the login environment into the systemd
  user session, including home-manager's `__HM_SESS_VARS_SOURCED` marker,
  so every terminal skips the variables. The macbook doesn't have
  this, as its terminals start from launchd with a clean environment.
  Anything that must work right after a switch should take its value from
  Nix directly, as `claude-unattended` does with its token path.
- Backs up with restic to backupServer (`hosts/personal/gibson/backup.nix`).
- A rebuild after a flake.lock update shows around 500 builds even when CI
  has pushed everything to attic. They're small config files and wrappers
  marked `allowSubstitutes = false`, which Nix makes locally rather than
  downloads. CI shows far fewer, as its Nix sets
  `always-allow-substitutes`.
- To keep gibson awake when asked, run `keep-awake on <duration>`
  (`features/desktop/hypr/_keep-awake.nix`), such as `keep-awake on 30m`,
  as my user and never with sudo. Don't start a `systemd-inhibit` of your
  own: `keep-awake off` and the Waybar toggle can't cancel one, and it can
  refuse a suspend I start by hand. `keep-awake status` shows what is
  holding off idle sleep. keep-awake only stops idle sleep, so the screens
  still dim, lock and turn off. To keep the screens on, use Waybar's idle
  inhibitor. The switch is a file in `/run/user/1000`, which Claude's
  sandbox can't write, so `on` and `off` need to run outside it.

Past problems:

- Waking from suspend or hibernate has caused the most common source of bugs.
  Displays, HDR metadata, OpenRGB, fans and motherboard sensors, and pcscd
  (YubiKey FIDO unlock) have each needed fixing after wake/resume.
- Past linux-zen updates have broken the boot (a workqueue panic in 7.3.4) and
  out-of-tree modules (xpad-noone).
- Games using a lot of GPU memory have frozen the desktop or crashed the
  kernel on NVIDIA 620 (2026-12-26). The signs in `journalctl -k` are
  `intermapRegisterDmaMapping: Failed to insert new mapping node` and a
  crash in `btreeUnlink`. `features/hardware/nvidia` patches the open
  module for it, tracked as `nvidia-open-dma-mapping`.
- Podman's user socket failed from the November 2026 reinstall until
  2026-12-28. The restore had brought back a link in
  `~/.config/systemd/user` to a Podman that was no longer in the store, and
  systemd reads that folder before `/etc/systemd/user`. If a user unit is
  `not-found` though NixOS provides it, run
  `find ~/.config/systemd/user -xtype l`. Snapshots from before that date
  still hold the links.
- Reboots waited 90 seconds on "Session 3 of User rickie" in December
  2026. Jellyfin Desktop hung partway through quitting, after Hyprland had
  exited beside it. With Hyprland up it quits in under half a second, but
  killing a headless cage under it didn't reproduce the hang, so the exact
  cause isn't known. `features/desktop/hypr/_quit-apps.nix` quits apps
  before the session stops. To see which app held up a reboot, run
  `journalctl -b -1 -g 'still running|Killing process'`. UWSM would order
  this too, but was turned down: every launch would need a `uwsm app`
  prefix, and it would replace little of the setup here.

## macbook

M2 MacBook Air on nix-darwin.

- Runs a `linux-builder` VM for Linux builds, started by hand with
  `linux-builder start`.
- qutebrowser's Qt stack is pinned to the last nixpkgs whose QtWebEngine is
  cached for darwin (the `nixpkgs-qtwebengine` input), tracked as
  `qtwebengine`.
- Dock entries are managed declaratively and pinned by store path.
- `~/Sync` links to the Sync folder in iCloud Drive. The macbook only
  receives that folder from syncMaster over Syncthing.
- App Store apps come back with `app-store-restore`. iPad apps and apps
  from vendors (Claude, the game launchers, Yubico Authenticator) go back by
  hand, as the bootstrap README lists.
- qutebrowser is made the default browser in Home Manager activation, which
  first unregisters every older build from Launch Services. macOS otherwise
  sends links to an old build that lacks the macbook overlay's patches.
- macOS was installed at the factory (13.0, November 2022) and has only
  been upgraded since; it was on 27.3 in December 2026.
- Backs up with restic to backupServer, like gibson
  (`hosts/personal/macbook/backup.nix`). It runs through
  `/usr/local/libexec/restic-backup-shell`, which holds the Full Disk
  Access grant; without the grant restic exits 3 and the job notifies
  "Backup incomplete". `features/services/restic-backup/_darwin.nix` says
  why a copy of `/bin/bash` can't do that job.
- "Operation not permitted" on a few files, while Mail and Messages back up
  fine, means the screen was locked, not that the grant is missing. macOS
  encrypts those files until an unlock, and it first failed a backup on
  2026-12-26. The job now finishes such a backup after the next unlock, so
  don't exclude the files.
- Overnight backups only run while it's plugged in, as macOS ends its brief
  wakes on battery whatever a program asks for.
- Apps hanging for 20 to 30 seconds after a wake, with `socketfilterfw`
  using CPU, came from Nix's store optimisation, which is why
  `features/core/system/nix/_module.nix` turns it off on macOS. On
  2026-12-28 `/nix/store/.links` held 861,000 files, and macOS read them all
  whenever it identified Syncthing. `lsof -d txt` shows whether a program is
  running from there.
- As of 2026-12-17, the bootstrap README's macbook restore hasn't been run
  end to end.
- restic is patched to skip an attribute that macOS sets on every folder in
  `~/Library/Containers`, tracked as `restic`. It made one tree blob reach
  513 MiB, and backupServer's offsite copy ran out of memory on it. Look
  for blobs that size with `restic cat index` if a copy or prune runs out
  of memory.

## attic, thevault, ca and webstandby

Proxmox LXC servers, deployed from personal machines with
`bootstrap/deploy.sh <host>`. Never switch on them locally, as they can't
fetch the private `nix-secrets` input.

- `attic` is the binary cache that CI and the personal hosts push to. It
  runs Tailscale only so GitHub Actions runners can reach the cache. The
  servers' VLANs can't reach haproxy, so they fetch from its address, and
  a new server needs adding to the allowlist in
  `features/servers/attic-server`.
- Pushes to `attic` are the slow part of a full CI build, not pulls. With
  128 KiB chunks, gibson's took from 3 to 80 minutes in November and
  December 2026, and the macbook's LAN uploads never reached 10 MiB/s. If
  they're still slow with 1 MiB chunks, look next at attic issue 382:
  atticd loses its SQLite tuning when it reopens its database connection.
- Compared on 2026-12-30 and kept attic: Harmonia only serves a machine's
  own store and takes no uploads. niks3 suits parallel CI better, but needs
  PostgreSQL and an S3 server, and memory is what the homelab is short of.
- `thevault` runs Vaultwarden.
- `ca` runs step-ca, the private ACME CA, on the mgmt VLAN. Its policy
  allows only one-level `*.home.arpa` names: `a.b.home.arpa` is refused.
- `webstandby` is the standby reverse proxy behind haproxy on the router,
  which prefers `webserver` (a Pi, see below). Both take the sites from
  `features/servers/web-proxy`, which explains the ports and how the two
  share certificate challenges.
- All four keep `system.stateVersion = "25.05"` from the install image.
  Don't bump it.
- Each one's Proxmox firewall file is generated from its config
  (`features/servers/proxmox-lxc-server`) and written by
  `bootstrap/deploy.sh`. `cluster.fw`, `host.fw` and the non-NixOS guests'
  files are kept by hand.
- To consider later: managing the Proxmox layer itself as code with
  OpenTofu and the bpg/proxmox provider: containers, VLAN tags,
  `cluster.fw` and every guest's firewall. That would cover creating a
  container too, which is still done by hand from the lxc-staging image.
  Decided on 2026-12-21 to generate only the NixOS guests' firewall files
  for now.
- What every server shares is `features/servers/server-base`, set with
  `features.servers.base.*`. A new server whose
  `bootstrap/servers/<host>.sh` delivers secrets needs
  `base.hasSecrets = true`, or a changed secret won't show up as a server
  that's behind.

## Raspberry Pi servers

`webserver` (Pi 5, 1 GB) is the primary reverse proxy and one of AdGuard's
two DNS resolvers (`features/servers/unbound-resolver`). It stays off
Proxmox so sites and DNS survive an outage there, which also means PBS
doesn't back it up: restic does. The other resolver is a non-NixOS
container that could take the same feature later. `ups-client` shuts the Pi
down when nexus says the UPS is running out.

`features/servers/raspberry-pi-server` covers the 64-bit Pis (3, 4, 5 and
their variants), not the 32-bit 2B or Zero, and needs a nixpkgs newer than
26.05 for the Pi 5's boot files.

- A new Pi starts from `hosts/images/pi-staging`, which says how to build
  the image and update the Pi's bootloader. NixOS never updates that.
- A Pi's clock doesn't survive a power cut. With a wrong clock, unbound's
  DNSSEC and ACME both fail.
- The mainline kernel needs help with the Pi 5's fan, which is on or off
  only (`features/servers/raspberry-pi-server/pi5-fan.dts`).
- The Pi 5's Ethernet can stop sending for 5 seconds or more while the link
  stays up. It showed as short haproxy `Layer4 timeout` alerts for
  webserver, with nothing in nginx's log, as `/health` requests aren't
  logged. The sign is `transmit queue 0 timed out` in `journalctl -k`.
  Turning its offloads off (tracked as `macb-offloads`) wasn't enough: it
  still stalled 35 times from 2026-12-24 to 2026-12-27. So the Pis load a
  copy of the driver with Raspberry Pi's fixes, `macb_rp1`, tracked as
  `macb-tx-stalls`. Without that module a Pi 5 has no Ethernet, as the
  kernel's own driver is kept from starting: pick the previous generation
  in the boot menu, with a screen and keyboard.
- Don't patch the Pis' whole kernel instead. It takes hours to build,
  natively as well as emulated on gibson, and most weekly flake.lock
  updates bring a new one.
- If a later kernel breaks that Ethernet altogether, the fallback is the
  nvmd/nixos-raspberrypi flake, which uses the Raspberry Pi kernel.

## CI

- `ci-checks.yml` runs the hook checks, `nix flake check` and the macbook
  eval on pull requests and pushes to main.
- `ci-full-build.yml` builds the hosts and pushes them to attic, only when
  flake.lock changes or when run by hand with `force_full_build`. It finds
  the servers in `hosts/servers/` by itself. On the weekly flake.lock PR it
  also posts gibson's and the macbook's `nvd-summary` closure diffs.
- `update-flake-lock.yaml` opens a flake.lock update every Saturday. Its
  `release-bump` job opens a PR moving `nixpkgs-stable` to a new NixOS
  release, and rebuilds that PR from main whenever main's flake.lock
  changes. Resolve a conflicted flake.lock by redoing the bump on main,
  never by hand.
- `audit-overlays.yaml` checks whether tracked workarounds are still
  needed, on pull requests that change flake.lock.
- `credential-expiry.yml` opens an issue before a CI credential, or the
  Claude token that `claude-unattended` uses, expires.
