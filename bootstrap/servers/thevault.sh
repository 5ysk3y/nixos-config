# shellcheck shell=bash
# Host-specific config for bootstrap/deploy.sh thevault
#
# To replace the container, start the new one from the lxc-staging image, at
# 192.168.20.150, and restore /var/lib/vaultwarden to it. Its config moves it
# to its own address, so stop the current one first, then:
#   TARGET=root@192.168.20.150 bootstrap/deploy.sh thevault
# Other deploys need no TARGET.

# Vaultwarden must never start without its real database in place, as it
# would create a fresh, empty one.
preflight_check() {
  echo "==> checking ${TARGET} is reachable"
  if ! ssh "${SSH_OPTS[@]}" -o ConnectTimeout=5 "$TARGET" 'true' 2>/dev/null; then
    echo "error: ${TARGET} is not reachable over SSH." >&2
    echo "       A new container needs TARGET set to its staging address: see" >&2
    echo "       the comment at the top of this file." >&2
    exit 1
  fi
  echo "==> checking for existing Vaultwarden data on ${TARGET}"
  if ! ssh "${SSH_OPTS[@]}" "$TARGET" 'test -f /var/lib/vaultwarden/db.sqlite3'; then
    echo "error: /var/lib/vaultwarden/db.sqlite3 not found on ${TARGET}." >&2
    echo "       Restore /var/lib/vaultwarden (the database and rsa_key files)" >&2
    echo "       first: Vaultwarden would create a new, empty database." >&2
    exit 1
  fi
}

push_secrets() {
  # push_secret (deploy.sh) creates /var/lib/vaultwarden-secrets itself:
  # on a genuinely fresh host this runs before the first switch has
  # applied the tmpfiles rule in features/servers/vaultwarden/_module.nix.
  sops --decrypt "$SECRETS_PATH/secrets/thevault/vaultwarden.env" \
    | push_secret /var/lib/vaultwarden-secrets/env vaultwarden.service
  # Read by restic at each run, so nothing to restart
  sops --decrypt "$SECRETS_PATH/secrets/thevault/restic.password" \
    | push_secret /var/lib/vaultwarden-secrets/restic-password
  sops --decrypt "$SECRETS_PATH/secrets/thevault/restic-rest-credentials" \
    | push_secret /var/lib/vaultwarden-secrets/restic-rest-credentials
}
