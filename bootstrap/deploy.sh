#!/usr/bin/env bash
# Deploys a server host, delivering its secrets as plain files over SSH.
# The servers have no age key and no sops-nix module, so they never decrypt
# anything themselves. Usage: bootstrap/deploy.sh <host>|all
#
# Host-specific detail lives in bootstrap/servers/<host>.sh, which may
# define push_secrets() and preflight_check() functions that run before the
# rebuild. The host is reached at the static address its config sets
# (features.servers.base.address), as root. TARGET=root@<ip>
# overrides that, such as for a first deploy to the staging address.
# ACTION=boot installs the new generation for the next boot without
# switching to it, for a change that only works once the container has
# moved, such as a new address on another VLAN.
#
# After the rebuild, a host with a vmid gets its Proxmox firewall file
# written from its config too (see the end of this script).
#
# `all` runs this script again for each bootstrap/servers/*.sh. One host
# failing doesn't stop the rest, and the exit status says whether any
# failed.
set -euo pipefail

HOST="${1:?usage: bootstrap/deploy.sh <host>|all}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ACTION="${ACTION:-switch}"
case "$ACTION" in
  switch | boot) ;;
  *)
    echo "error: ACTION must be switch or boot, not ${ACTION}" >&2
    exit 1
    ;;
esac

if [ "$HOST" = "all" ]; then
  FAILED=()
  for server_script in "$SCRIPT_DIR"/servers/*.sh; do
    name="$(basename "$server_script" .sh)"
    echo "=== deploying $name ==="
    # TARGET names one host, so every host here uses its own address
    if ! TARGET="" "$0" "$name"; then
      echo "!!! $name failed, continuing with the rest" >&2
      FAILED+=("$name")
    fi
  done
  if [ "${#FAILED[@]}" -gt 0 ]; then
    echo "error: failed to deploy: ${FAILED[*]}" >&2
    exit 1
  fi
  echo "==> all servers deployed successfully"
  exit 0
fi

SERVER_SCRIPT="$SCRIPT_DIR/servers/$HOST.sh"

if [ ! -f "$SERVER_SCRIPT" ]; then
  echo "error: no bootstrap/servers/$HOST.sh for host '$HOST'" >&2
  exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
  echo "error: working tree is dirty — commit first. A switch built from an" >&2
  echo "       uncommitted tree can't be reproduced from git history alone." >&2
  exit 1
fi

# For push_secrets(): write stdin to <dest> on $TARGET as a root-only file,
# creating its directory if needed. If the content changed and <unit> is
# given, try-restart it (a restart only if it's running), so the service
# picks up a rotated secret even when the switch below leaves the unit
# itself unchanged.
#
# Empty input is refused before anything reaches the server. A failed
# `sops --decrypt` in the pipe feeding this prints nothing, and installing
# that would replace the live secret with an empty file and restart the
# service on it. The x keeps a trailing newline that $(...) would strip.
push_secret() {
  local dest="$1" unit="${2:-}" remote content
  content="$(cat; printf x)"
  content="${content%x}"
  if [ -z "$content" ]; then
    echo "error: no content for $dest (did decryption fail?); left it unchanged" >&2
    return 1
  fi
  read -r -d '' remote <<'REMOTE' || true
set -eu
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
cat >"$tmp"
mkdir -p -m 0700 "$(dirname "$dest")"
if ! cmp -s "$tmp" "$dest"; then
  install -m 0600 "$tmp" "$dest"
  echo "    updated $dest"
  if [ -n "$unit" ] && systemctl is-active --quiet "$unit"; then
    systemctl restart "$unit"
  fi
fi
REMOTE
  # shellcheck disable=SC2029 # dest/unit are meant to expand here, %q-quoted
  printf '%s' "$content" |
    ssh "${SSH_OPTS[@]}" "$TARGET" "dest=$(printf '%q' "$dest"); unit=$(printf '%q' "$unit"); $remote"
}

# shellcheck source=/dev/null
source "$SERVER_SCRIPT"
if [ -z "${TARGET:-}" ]; then
  address="$(nix eval --raw ".#nixosConfigurations.${HOST}.config.features.servers.base.address")"
  TARGET="root@${address}"
fi

# SSH authenticates with the YubiKey through gpg-agent: root's
# authorized_keys on the servers holds both YubiKeys' keys
# (features/core/ssh-keys). Expect a PIN prompt or a touch per connection.
# DEPLOY_KEY=<file> uses a key file instead, with -i so the file never
# reaches gpg-agent (which would import it and ask for a passphrase to
# store it under).
if [ -z "${NIX_SSHOPTS:-}" ]; then
  if [ -n "${DEPLOY_KEY:-}" ]; then
    export NIX_SSHOPTS="-i $DEPLOY_KEY"
  elif [ -n "${SSH_AUTH_SOCK:-}" ]; then
    # Named explicitly so SSH_OPTS below is never empty, which bash 3.2
    # (macOS's /bin/bash) treats as unbound under set -u
    export NIX_SSHOPTS="-o IdentityAgent=$SSH_AUTH_SOCK"
  else
    echo "error: SSH_AUTH_SOCK isn't set, so gpg-agent can't offer the YubiKey;" >&2
    echo "       start a new login shell, or set DEPLOY_KEY=<key file>" >&2
    exit 1
  fi
fi
# shellcheck disable=SC2206
SSH_OPTS=($NIX_SSHOPTS)

if declare -F preflight_check > /dev/null; then
  preflight_check
fi

if declare -F push_secrets > /dev/null; then
  echo "==> pushing secrets to ${TARGET}"
  push_secrets
fi

EXTRA_REBUILD_ARGS=()
if [ "$(uname -s)" = "Darwin" ]; then
  # macOS can't build or execute x86_64-linux directly: --no-reexec skips
  # nixos-rebuild's self-reexec-for-target-platform step (which is exactly
  # what fails on macOS), and --build-host delegates the actual build to the
  # target. Evaluation still happens locally — only the build step moves, so
  # this gives the server no new access.
  EXTRA_REBUILD_ARGS+=(--no-reexec --build-host "$TARGET")
fi

echo "==> building + ${ACTION} .#${HOST} on ${TARGET}"
nixos-rebuild "$ACTION" --flake ".#${HOST}" --target-host "$TARGET" "${EXTRA_REBUILD_ARGS[@]}"

# Then the container's Proxmox firewall file, generated from the same
# config (features/servers/proxmox-lxc-server). It comes after the rebuild
# because its ipfilter allows only the host's configured address: written
# first, it would cut off a first deploy to the staging address. A file
# that differs is shown as a diff and written only on a yes, and the old
# one is kept on the Proxmox host under /root/pve-firewall-backup.
# PROXMOX=root@<ip> overrides the Proxmox host.
# Only containers have the option: other hosts have no Proxmox firewall file
vmid="$(nix eval --json ".#nixosConfigurations.${HOST}.config.features.servers" --apply 's: s.proxmox.vmid or null')"
if [ "$vmid" = "null" ]; then
  echo "==> no vmid set for ${HOST}, so its Proxmox firewall file is left alone"
  exit 0
fi
PROXMOX="${PROXMOX:-root@192.168.10.10}"
hostname="$(nix eval --raw ".#nixosConfigurations.${HOST}.config.networking.hostName")"
fw_file="$(mktemp)"
trap 'rm -f "$fw_file"' EXIT
nix eval --raw ".#nixosConfigurations.${HOST}.config.system.build.proxmoxFirewall" > "$fw_file"

echo "==> checking CT ${vmid}'s Proxmox firewall on ${PROXMOX}"
read -r -d '' remote_diff <<'REMOTE' || true
set -eu
conf="/etc/pve/lxc/$vmid.conf"
# Refuse a vmid that belongs to another container: a wrong number would
# replace some other guest's rules
ct_name=$(sed -n 's/^hostname: //p' "$conf" 2>/dev/null | head -n 1)
if [ "$(printf '%s' "$ct_name" | tr 'A-Z' 'a-z')" != "$(printf '%s' "$hostname" | tr 'A-Z' 'a-z')" ]; then
  echo "error: CT $vmid is '${ct_name:-missing}', not '$hostname'; left its firewall file alone" >&2
  exit 2
fi
new=$(mktemp)
cat > "$new"
dest="/etc/pve/firewall/$vmid.fw"
if [ -f "$dest" ] && cmp -s "$new" "$dest"; then rm -f "$new"; exit 0; fi
old="$dest"
[ -f "$dest" ] || old=/dev/null
diff -u "$old" "$new" --label "$dest (now)" --label "$dest (from ${hostname}'s config)" || true
echo "$new"
exit 1
REMOTE
set +e
# shellcheck disable=SC2029 # vmid/hostname are meant to expand here, %q-quoted
diff_out="$(ssh "${SSH_OPTS[@]}" "$PROXMOX" "vmid=$(printf '%q' "$vmid"); hostname=$(printf '%q' "$hostname"); $remote_diff" < "$fw_file")"
status=$?
set -e
case "$status" in
  0)
    echo "    unchanged"
    exit 0
    ;;
  1) ;;
  *) exit 1 ;;
esac

staged="$(printf '%s\n' "$diff_out" | tail -n 1)"
printf '%s\n' "$diff_out" | sed '$d'
printf 'Write this to CT %s'\''s Proxmox firewall? [y/N] ' "$vmid"
answer=""
read -r answer < /dev/tty || true
read -r -d '' remote_write <<'REMOTE' || true
set -eu
dest="/etc/pve/firewall/$vmid.fw"
if [ "$answer" != "y" ]; then rm -f "$staged"; exit 0; fi
if [ -f "$dest" ]; then
  mkdir -p -m 0700 /root/pve-firewall-backup
  cp "$dest" "/root/pve-firewall-backup/$vmid.fw.$(date +%Y%m%d-%H%M%S)"
fi
cat "$staged" > "$dest"
rm -f "$staged"
echo "    wrote $dest"
REMOTE
# shellcheck disable=SC2029 # as above
ssh "${SSH_OPTS[@]}" "$PROXMOX" "vmid=$(printf '%q' "$vmid"); staged=$(printf '%q' "$staged"); answer=$(printf '%q' "$answer"); $remote_write"
if [ "$answer" != "y" ]; then
  echo "    left unchanged: CT ${vmid}'s Proxmox firewall doesn't match ${HOST}'s config" >&2
fi
