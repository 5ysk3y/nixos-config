# shellcheck shell=bash
# Host-specific config for bootstrap/deploy.sh webstandby, which sources
# this file. webstandby has no secrets, so there's no push_secrets().
#
# The new container starts from the lxc-staging image at 192.168.20.150,
# and its config moves it to 192.168.20.7, which the old Debian webstandby
# (CT 109) still holds. So stop CT 109 first, then:
#   TARGET=root@192.168.20.150 bootstrap/deploy.sh webstandby
# Keep CT 109 until the new one has its certificates and haproxy's check
# passes: starting it again (with the new one stopped) is the rollback.
# Every deploy after that needs no TARGET.

preflight_check() {
  # The old container answering on .7 means the new one would take an
  # address that's in use
  if [ "${TARGET:-}" = "root@192.168.20.150" ] && curl -s -o /dev/null -m 3 http://192.168.20.7/health; then
    echo "error: 192.168.20.7 still answers; stop the old webstandby (CT 109) first" >&2
    exit 1
  fi
}
