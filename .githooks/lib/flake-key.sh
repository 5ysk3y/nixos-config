#!/usr/bin/env bash
# flake_key <commit>: prints a hash of everything in the commit that an
# evaluation of the flake could depend on: all of it but dotfiles and
# top-level Markdown. Commits with the same key evaluate the same, so a
# hook can reuse an earlier result. Sourced by pre-push and post-merge.
flake_key() {
  git ls-tree "$1" | grep -vE $'\t(\\..*|.*\\.md)$' | git hash-object --stdin
}
