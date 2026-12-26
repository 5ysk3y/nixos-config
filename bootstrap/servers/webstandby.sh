# shellcheck shell=bash
# Host-specific config for bootstrap/deploy.sh webstandby, which sources
# this file. webstandby has no secrets, so there's no push_secrets().
#
# To replace the container, start the new one from the lxc-staging image,
# at 192.168.20.150. Its config moves it to 192.168.20.7, so stop the
# current one first, then:
#   TARGET=root@192.168.20.150 bootstrap/deploy.sh webstandby
# Keep the old container until the new one has its certificates and
# haproxy's check passes: starting it again (with the new one stopped) is
# the rollback. Other deploys need no TARGET.

preflight_check() {
  # An answer on .7 means the new container would take an address that's in use
  if [ "${TARGET:-}" = "root@192.168.20.150" ] && curl -s -o /dev/null -m 3 http://192.168.20.7/health; then
    echo "error: 192.168.20.7 still answers; stop the current webstandby first" >&2
    exit 1
  fi
}
