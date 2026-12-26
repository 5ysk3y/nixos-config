# shellcheck shell=bash
# Host-specific config for bootstrap/deploy.sh webserver, which sources
# this file.
#
# To replace the Pi, start the new one from the pi-staging image, at
# 192.168.20.150. Its config moves it to 192.168.20.5, so power the current
# one off first, then install for the next boot, as switching would move
# the address in the middle of the deploy:
#   ACTION=boot TARGET=root@192.168.20.150 bootstrap/deploy.sh webserver
#   ssh root@192.168.20.150 reboot
# Keep the old Pi and its card until the new one has its certificates and
# haproxy's check passes: swapping them back is the rollback. Other deploys
# need no TARGET.

preflight_check() {
  # An answer on .5 means the new Pi would take an address that's in use
  if [ "${TARGET:-}" = "root@192.168.20.150" ] && curl -s -o /dev/null -m 3 http://192.168.20.5/health; then
    echo "error: 192.168.20.5 still answers; power off the current webserver first" >&2
    exit 1
  fi
}

push_secrets() {
  # Read by restic at each run, so nothing to restart
  sops --decrypt "$SECRETS_PATH/secrets/webserver/restic.password" \
    | push_secret /var/lib/webserver-secrets/restic-password
  sops --decrypt "$SECRETS_PATH/secrets/webserver/restic-rest-credentials" \
    | push_secret /var/lib/webserver-secrets/restic-rest-credentials
  sops --decrypt "$SECRETS_PATH/secrets/webserver/ups.password" \
    | push_secret /var/lib/ups-client-secrets/password upsmon.service
}
