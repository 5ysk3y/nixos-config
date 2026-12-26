# Hosts

The attribute name is what goes after `#` in a flake reference, for
example `.#nixosConfigurations.thevault`.

| Attribute | Kind | System | Profiles (system / home) |
|---|---|---|---|
| `gibson` | `nixos` | x86_64-linux | base, personal, desktop / common, personal, desktop |
| `macbook` | `darwin` | aarch64-darwin | base, personal, desktop / common, personal, darwin |
| `attic` | `nixos-minimal` | x86_64-linux | base, lxc-server / none |
| `thevault` | `nixos-minimal` | x86_64-linux | base, lxc-server / none |
| `ca` | `nixos-minimal` | x86_64-linux | base, lxc-server / none |
| `webstandby` | `nixos-minimal` | x86_64-linux | base, lxc-server / none |
| `webserver` | `nixos-minimal` | aarch64-linux | base, pi-server / none |

A `nixos-minimal` host gets neither sops-nix nor Home Manager.

Each section lists the problems a host has had, taken from past fix
commits. Search `git log --grep` for the details before re-debugging one.

## gibson

My main desktop PC.

- linux-zen kernel (`hardware-configuration.nix`), NVIDIA on the production
  driver branch (`features/hardware/nvidia`), SteelSeries mouse, BenQ EX2780Q
  Primary Monitor, and 2 side monitors: BenQ GL2460 + Ancor VG248. Speaker
  configuration is in `speakers.nix`.
- Disk is LUKS2, then LVM, with a 32G swap volume that also holds the
  hibernation image (`disko.nix`). The games disk is optional at boot.
- Hyprland desktop with HDR, monitors as described and OpenRGB controlled case
  lighting (`rgb.nix`).
- A new `home.sessionVariables` entry only reaches terminals after a fresh
  login. Hyprland's startup copies the login environment into the systemd
  user session, including home-manager's `__HM_SESS_VARS_SOURCED` marker,
  so every terminal skips `hm-session-vars.sh`. The macbook doesn't have
  this, as its terminals start from launchd with a clean environment.
  Anything that must work right after a switch should take its value from
  Nix directly, as `commit-msg` does with its token path.
- Backups handled with restic to a networked backup host (`backup.nix`).
- Nix builds are capped at 4 jobs of 4 cores, as per the CPU.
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
  module for it, tracked in its `_overlay-entries.nix`.

## macbook

M2 MacBook Air on nix-darwin.

- Runs a `linux-builder` VM for Linux builds, started by hand with
  `linux-builder start`.
- qutebrowser's Qt stack is pinned to the last nixpkgs whose QtWebEngine is
  cached for darwin (the `nixpkgs-qtwebengine` input), tracked in
  `overlays/overlay-entries.nix`.
- Dock entries are managed declaratively and pinned by store path.
- `~/Sync` links into iCloud Drive (`CloudDocs/Sync`). The macbook only
  receives that folder from syncMaster over Syncthing.
- App Store apps come back with `app-store-restore`. iPad apps and apps
  from vendors (Claude, the game launchers, Yubico Authenticator) go back by
  hand, as the bootstrap README lists.
- qutebrowser is made the default browser in Home Manager activation, which
  first unregisters every older build from Launch Services. macOS otherwise
  sends links to an old build that lacks the macbook overlay's patches.
- macOS was installed at the factory (13.0, November 2022) and has only
  been upgraded since; it was on 27.3 in December 2026.
- Backups handled with restic to the same rest-server as gibson
  (`backup.nix`), tried hourly by launchd and run once a day when at
  home. They run through `/usr/local/libexec/restic-backup-shell`, a
  small root-only launcher that holds the Full Disk Access grant; without
  it restic exits 3 and the job notifies "Backup incomplete". A copy of
  `/bin/bash` can't do this job: macOS's launch constraints kill Apple's
  binaries run from anywhere else (OS_REASON_CODESIGNING). The bootstrap
  README's macbook restore hasn't been run end to end yet.
- The macbook's restic is patched (`overlays/overlay-entries.nix`) to skip
  the `com.apple.data-container-personality` attribute. macOS puts a
  3-5 MB plist in it on every folder in `~/Library/Containers`, and restic
  keeps attributes in the directory's tree blob, which is never split. The
  Containers tree reached 513 MiB, and backupServer's offsite copy was
  killed for lack of memory each time it reached it. Look for blobs that
  size with `restic cat index` if a copy or prune runs out of memory.

## attic, thevault, ca and webstandby

Proxmox LXC servers, deployed from personal machines with
`bootstrap/deploy.sh <host>`. Never switch on them locally, as they can't
fetch the private `nix-secrets` input.

- `attic` is the binary cache that CI and the personal hosts push to. It
  runs Tailscale only so GitHub Actions runners can reach the cache. The
  servers fetch from its address on 8080, as their VLANs can't reach
  haproxy, so a new server needs adding to the allowlist in
  `features/servers/attic-server`.
- `thevault` runs Vaultwarden and a Zabbix agent. Its env file is placed
  outside the store by `bootstrap/servers/thevault.sh`.
- `ca` runs step-ca, the private ACME CA, on the mgmt VLAN. Its
  intermediate's key and password are placed outside the store by
  `bootstrap/servers/ca.sh`. Its public certificates are in
  `hosts/servers/ca/pki/`. The CA's policy allows
  only one-level `*.home.arpa` names: `a.b.home.arpa` is refused.
- `webstandby` is the standby reverse proxy behind haproxy on the router,
  which prefers `webserver` (a Pi, see below). The sites live in
  `features/servers/web-proxy`, which both take. Each proxy orders its
  own certificates by HTTP-01, and since haproxy sends the CA's check to
  whichever proxy is up, a proxy without the token fetches it from its
  peer on 8081. haproxy can reach the proxies on 8080 and 8443 with the
  PROXY protocol; 80 and 443 stay plain for theMonitor and direct tests.
- All four keep `system.stateVersion = "25.05"` from the install image.
  Don't bump it.
- Each one's Proxmox firewall file (`/etc/pve/firewall/<vmid>.fw`) is
  generated from its config (`system.build.proxmoxFirewall`: `ipfilter`
  on its address, plus its firewall rules) and written by
  `bootstrap/deploy.sh` after a switch. It's a second layer the container
  can't switch off. `cluster.fw`, `host.fw` and the non-NixOS guests'
  files are still kept by hand.
- To consider later: managing the Proxmox layer itself as code with
  OpenTofu and the bpg/proxmox provider: containers, VLAN tags,
  `cluster.fw` and every guest's firewall. That would cover creating a
  container too, which is still done by hand from the lxc-staging image.
  Decided on 2026-12-21 to generate only the NixOS guests' firewall files
  for now.
- What every server shares (static address on eth0, SSH for the deploy
  hosts, garbage collection for small disks) is
  `features/servers/server-base`, set with `features.servers.base.*`.
  Each server also reports the system it's running on port 9180, to the
  deploy hosts only, and `.githooks/post-merge` compares that with what
  main builds. A new server that `bootstrap/servers/<host>.sh` delivers
  secrets to needs `base.hasSecrets = true`, or a changed secret won't
  show up as a server that's behind.
  `proxmox-lxc-server` adds the container parts (`vmid`, the Proxmox
  firewall file), and `raspberry-pi-server` the Pi parts.

## Raspberry Pi servers

`webserver` (Pi 5, 1 GB) is the primary reverse proxy, replacing a Pi 2B, and
one of AdGuard's two DNS resolvers (`features/servers/unbound-resolver`).
The other resolver is a non-NixOS container that could take the same
feature later. It stays off Proxmox so sites and DNS survive an outage
there. unbound doesn't know `home.arpa`, so the host itself must keep
using AdGuard for DNS, or it can't find the CA. It isn't a Proxmox
guest, so PBS doesn't back it up: restic does, to the old Pi's repository
on backupServer. `ups-client` shuts it down when nexus says the UPS is
running out. `bootstrap/servers/webserver.sh` delivers both passwords.

Pi servers use the `pi-server` profile
(`features/servers/raspberry-pi-server`), which boots from an SD card
through nixpkgs' own aarch64 SD image, with the mainline
kernel and U-Boot. Pinned nixpkgs needs to be newer than 26.05 for the
Pi 5's boot files. That covers the 64-bit Pis (3, 4, 5 and
their variants), not the 32-bit 2B or Zero.

- A new Pi starts from `hosts/images/pi-staging` at 192.168.20.150, the
  same staging address as lxc-staging, and takes its first deploy there.
- Build aarch64 on the MacBook's linux-builder (native) or on gibson
  (emulated through `boot.binfmt.emulatedSystems`).
- NixOS never updates the Pi's bootloader EEPROM: use Raspberry Pi
  Imager's bootloader image for that.
- The mainline kernel (as of 7.3) doesn't describe the Pi 5's temperature
  sensor or fan, so `raspberry-pi-server` adds them with a device tree
  overlay (`pi5-fan.dts`): the fan comes on at 60C and stops at 50C. It's
  on or off only, as the Pi 5's PWM has no mainline driver.
- A Pi's clock doesn't survive a power cut, and the service VLAN can't
  reach time servers on the internet, so Pis take the time from the
  router. With a wrong clock, unbound's DNSSEC and ACME both fail.
- The Pi 5's Ethernet (on its RP1 chip) works with the mainline kernel:
  pi-staging answered on the network on 2026-12-23. If a later kernel
  breaks it, the fallback is the nvmd/nixos-raspberrypi flake, which uses
  the Raspberry Pi kernel.
- That Ethernet's driver (`macb`) can stop sending for 5 seconds or more
  while the link stays up. On 2026-12-23 it showed as short haproxy
  `Layer4 timeout` alerts for webserver, with nothing in nginx's log, as
  `/health` requests aren't logged. The sign is `transmit queue 0 timed
  out` in `journalctl -k`. Large TSO frames set it off, so
  `raspberry-pi-server` turns off TSO, GSO and scatter-gather, tracked in
  its `_overlay-entries.nix`. Udev applies that at boot, so reboot after
  the first deploy that has it. If the stalls continue with the offloads
  off, the next step is patching the kernel with the macb fixes from
  raspberrypi/linux's rpi-6.18.y branch.

## CI

- `ci-checks.yml` runs statix, the hook checks, `nix flake check` and the
  macbook eval on pull requests and pushes to main that touch relevant
  files.
- `ci-full-build.yml` builds the hosts on pull requests that change
  flake.lock, or when run by hand with `force_full_build`, and pushes the
  results to attic. It finds the servers in `hosts/servers` by itself, and
  builds the Pi ones on an ARM runner. Other changes are only evaluated by
  `ci-checks.yml`.
  On the weekly flake.lock PR it also posts gibson's and the macbook's
  `nvd-summary` closure diffs as one comment.
- `update-flake-lock.yaml` opens a flake.lock update every Saturday. Its
  `release-bump` job opens a PR moving `nixpkgs-stable` to a new NixOS
  release, and rebuilds that PR from main whenever main's flake.lock
  changes while it's open. Resolve a conflicted flake.lock by redoing the
  bump on main, never by hand.
- `audit-overlays.yaml` checks whether temporary overlays, and other
  workarounds tracked with `trackingOnly`, are still needed, on pull
  requests that change flake.lock.
