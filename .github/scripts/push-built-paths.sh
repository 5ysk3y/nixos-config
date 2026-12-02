#!/usr/bin/env bash
# Pushes what a full build produced to the attic cache.
# Run by .github/workflows/ci-full-build.yml after the build step, with:
#   ATTIC_HOST     the cache's host on the tailnet
#   ATTIC_TOKEN    a token that can push to home-cache
#   BUILD_OUTCOME  the build step's outcome: success or failure
#   INSTALLABLES   the installables the build step built, space-separated
#
# After a success it pushes the built systems (./result, ./result-1, ...).
# After a failure it pushes every output of those systems' derivations that
# is in the store, which is whatever this run built before and around the
# failure. The re-run after a fix then only rebuilds what the fix changed.
#
# Only what CI built gets uploaded: attic skips paths it already has and
# paths signed by the cache's upstream (cache.nixos.org), which machines
# fetch from there. Those were 75-88% of push time over the tailnet, and
# both failed uploads seen. -j 1 keeps the load on attic down.
#
# Plain bash 3.2 (no mapfile), as macOS runners run it with /bin/bash.
set -euo pipefail

paths="$(mktemp)"

case "${BUILD_OUTCOME:-}" in
  success)
    for link in result result-*; do
      if [ -e "$link" ]; then echo "$link"; fi
    done >"$paths"
    ;;
  failure)
    if [ -z "${INSTALLABLES:-}" ]; then
      echo "The build step failed before it started building. Nothing to push."
      exit 0
    fi
    # Answered from the evaluation cache the build step filled. Fails when
    # evaluation did, in which case nothing was built.
    # shellcheck disable=SC2086 # one installable per word
    if ! drvs="$(nix path-info --derivation --no-write-lock-file $INSTALLABLES)"; then
      echo "Evaluation failed, so nothing was built. Nothing to push."
      exit 0
    fi
    # --include-outputs adds the outputs of these derivations and their
    # dependencies that exist in the store, with their closures.
    # shellcheck disable=SC2086 # one derivation per word
    nix-store --query --requisites --include-outputs $drvs \
      | grep -v '\.drv$' >"$paths" || true
    ;;
  *)
    echo "::error::push-built-paths: unexpected BUILD_OUTCOME '${BUILD_OUTCOME:-}'"
    exit 1
    ;;
esac

echo "$(wc -l <"$paths" | tr -d ' ') paths to push"
if [ ! -s "$paths" ]; then
  exit 0
fi

nix run --inputs-from . nixpkgs#attic-client -- \
  login home "http://${ATTIC_HOST}:8080" "$ATTIC_TOKEN"
nix run --inputs-from . nixpkgs#attic-client -- \
  push home:home-cache -j 1 --stdin <"$paths"
