# shellcheck shell=bash
# Host-specific config for bootstrap/deploy.sh webserver, which sources
# this file. webserver has no secrets, so there's no push_secrets().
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
