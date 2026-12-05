#!/usr/bin/env bash
# Runs actionlint on the GitHub Actions workflows. It checks expressions,
# job and step references and the inputs passed to actions (local
# composite ones included). It also runs shellcheck on every `run:` block,
# which the shellcheck.sh hook doesn't see.
#
# Used by .githooks/pre-commit (with --cached: lints the staged workflows,
# and only when something under .github/ is staged) and the CI lint job
# (lints the checkout).
set -euo pipefail

cached=false
[ "${1:-}" = "--cached" ] && cached=true

repo_root=$(git rev-parse --show-toplevel)
cd "$repo_root"

if $cached; then
  if ! git diff --cached --name-only --diff-filter=ACMR | grep -q '^\.github/'; then
    echo "  no staged changes under .github/"
    exit 0
  fi
  # Lint the staged contents. actionlint reads local actions' action.yml
  # too, so the whole index is mirrored, not only the staged workflows.
  # It finds the project root by its .git directory, hence the git init.
  mirror=$(mktemp -d "${TMPDIR:-/tmp}/actionlint.XXXXXX")
  trap 'rm -rf "$mirror"' EXIT
  git checkout-index -a --prefix="$mirror/"
  # Git exports GIT_DIR and friends to hooks. Left set, git init
  # reinitialises this repository instead of creating the mirror's, and in
  # a worktree that writes core.bare = true to the shared config.
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
  git init -q "$mirror"
  cd "$mirror"
fi

# nixpkgs' actionlint is wrapped with shellcheck and pyflakes on its PATH
if nix run --inputs-from "$repo_root" nixpkgs#actionlint; then
  echo "  all workflows pass actionlint ✓"
else
  echo "Fix the actionlint findings above. A shellcheck finding in a run:" >&2
  echo "block can be silenced with a '# shellcheck disable=SCxxxx' line in it." >&2
  exit 1
fi
