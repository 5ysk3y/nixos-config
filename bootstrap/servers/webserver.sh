# shellcheck shell=bash
# Host-specific config for bootstrap/deploy.sh webserver, which sources
# this file.
#
# A new Pi starts from the pi-staging image at 192.168.20.150, and its
# config moves it to 192.168.20.5, which the old Pi 2B holds. So power the
# old one off first, then install for the next boot, as switching would
# move the address in the middle of the deploy:
#   ACTION=boot TARGET=root@192.168.20.150 bootstrap/deploy.sh webserver
#   ssh root@192.168.20.150 reboot
# Keep the old Pi and its card until the new one has its certificates and
# haproxy's check passes: swapping them back is the rollback. Every deploy
# after that needs no TARGET.

preflight_check() {
  # The old Pi answering on .5 means the new one would take an address
  # that's in use
  if [ "${TARGET:-}" = "root@192.168.20.150" ] && curl -s -o /dev/null -m 3 http://192.168.20.5/health; then
    echo "error: 192.168.20.5 still answers; power off the old webServer first" >&2
    exit 1
  fi
}

push_secrets() {
  SECRETS_PATH="$(nix eval --impure --raw --expr '(builtins.getFlake (toString ./.)).inputs.nix-secrets.outPath')"
  # Read by restic at each run, so nothing to restart
  sops --decrypt "$SECRETS_PATH/secrets/webserver/restic.password" \
    | push_secret /var/lib/webserver-secrets/restic-password
  sops --decrypt "$SECRETS_PATH/secrets/webserver/restic-rest-credentials" \
    | push_secret /var/lib/webserver-secrets/restic-rest-credentials
  sops --decrypt "$SECRETS_PATH/secrets/webserver/ups.password" \
    | push_secret /var/lib/ups-client-secrets/password upsmon.service
}
