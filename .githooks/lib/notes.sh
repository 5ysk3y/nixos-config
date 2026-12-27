#!/usr/bin/env bash
# Keeps Claude's notes (the Markdown under .claude) in step with the repo.
# When a branch changes a file or folder that a note is about, the note gets
# checked against that change before it's pushed. One that still holds needs
# no commit: the verdict is kept in .git/notes-checked, by what the branch
# changed, so it outlasts a rebase, an amend or main moving on.
#
# The notes say what they're about by naming it in backticks:
#   `path/to/file`, `path/to/dir`  must exist, and is followed for changes
#   `file.nix`                     the same, if only one file has that name
#   `path/to/dir/`                 must exist, but its contents aren't followed
#   `nixpkgs-<name>`               must be a flake input
#   tracked as `<id>`              must be in an overlay-entries.nix, so the
#                                  note has to go when the workaround does
#   <!-- names: <dir>/* -->        the file must name everything in <dir>,
#                                  or with */, every top-level folder
#   yet, until, for now, currently need a date or a "tracked as"
#
# notes.sh check [--cached | <commit>]
#   exits 1 if a note is wrong, 2 if a change needs checking against the notes
# notes.sh checked [--at <commit>] <path>...
#   remembers that the notes on what's staged, or in <commit>, hold
# notes.sh update
#   has Claude do both for HEAD, and exits 3 if that changed any notes
#
# Used by pre-commit, pre-push and the CI notes job.
set -euo pipefail

self=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/notes.sh
cd "$(git rev-parse --show-toplevel)"
verdicts=$(git rev-parse --git-common-dir)/notes-checked
tmp=$(mktemp -d "${TMPDIR:-/tmp}/notes.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# Prints what the notes in a tree refer to, one per line:
#   wrong <where> <what's wrong>
#   about <path> <where> <the note>
scan() {
  local tree=$1 f
  git ls-tree -r -t "$tree" >"$tmp/tree"
  git show "$tree:flake.nix" >"$tmp/flake"
  git grep --no-color -h -e . "$tree" -- '*overlay-entries.nix' >"$tmp/tracked" || true
  mkdir -p "$tmp/notes"
  while IFS= read -r f; do
    git show "$tree:$f" >"$tmp/notes/%${f//\//%}"
  done < <(cut -f 2 "$tmp/tree" | grep -E '^\.claude/.*\.md$')

  awk '
    function word(name, text) {
      gsub(/[.]/, "[.]", name)
      return text ~ ("(^|[^A-Za-z0-9_-])" name "([^A-Za-z0-9_-]|$)")
    }
    function wrong(what) { print "wrong\t" where "\t" what }

    # One name in backticks. Commands, placeholders, options and paths
    # outside the repo are left alone.
    function refer(name,    place, path) {
      sub(/ .*/, "", name)
      if (name ~ /^nixpkgs-[a-z-]+$/) {
        if (!word(name, flake)) wrong("`" name "` is not a flake input")
        return
      }
      if (name !~ /^[A-Za-z0-9._][A-Za-z0-9._\/-]*$/ || name ~ /^\.\.?\/?$/) return
      if (name !~ /\// && name !~ /[A-Za-z0-9_-]\.(nix|sh|ya?ml|dts)$/) return
      place = sub(/\/$/, "", name)
      path = (name in id) ? name : ends[name] == 1 ? full[name] : ""
      if (path == "" && !ends[name]) wrong("`" name "` is not in the repo")
      # Nearly every change to the inputs would touch flake.*, and the notes
      # themselves are in .claude
      else if (path != "" && !place && path !~ /^(flake\.(nix|lock)$|\.claude(\/|$))/)
        print "about\t" path "\t" where "\t" note
    }

    # A note is one bullet, paragraph or table row
    function finish(    rest, name) {
      if (note == "") return
      rest = note
      while (match(rest, /tracked as `[^`]+`/)) {
        name = substr(rest, RSTART + 12, RLENGTH - 13)
        if (!index(tracked, "id = \"" name "\"")) wrong("`" name "` is no longer a tracked workaround, so this may need to go")
        rest = substr(rest, RSTART + RLENGTH)
      }
      if (tolower(note) ~ /(^|[^a-z])(yet|until|for now|currently)([^a-z]|$)/ && note !~ /20[0-9][0-9]-[0-9][0-9]|tracked as `/)
        wrong("sounds temporary, so add a date or a \"tracked as\": " note)
      rest = note
      while (match(rest, /`[^`]+`/)) {
        name = substr(rest, RSTART + 1, RLENGTH - 2)
        rest = substr(rest, RSTART + RLENGTH)
        refer(name)
      }
      note = ""
    }

    # Everything in a folder that the file says it names in full
    function finish_file(    i, n, dirs, path, base, found, top) {
      finish()
      n = split(names, dirs, " ")
      where = file
      for (i = 1; i <= n; i++) {
        found = 0
        top = dirs[i] == "*/"
        for (path in id) {
          base = path
          sub(/.*\//, "", base)
          if (top ? !(path in folder) || base != path : dirs[i] "/" base != path) continue
          found = 1
          if (!word(base, all)) wrong("does not mention `" path "`")
        }
        if (!found) wrong("`" dirs[i] "/` is empty or gone")
      }
      names = all = ""
    }

    FILENAME == ARGV[1] {
      path = $0
      sub(/^[^\t]*\t/, "", path)
      whole = path
      id[whole]
      if ($2 == "tree") folder[whole]
      do {
        if (++ends[path] == 1) full[path] = whole
      } while (sub(/^[^\/]*\//, "", path))
      next
    }
    FILENAME == ARGV[2] { if ($1 !~ /^#/) flake = flake "\n" $0; next }
    FILENAME == ARGV[3] { if ($1 !~ /^#/) tracked = tracked "\n" $0; next }

    FNR == 1 {
      finish_file()
      file = FILENAME
      sub(/.*\//, "", file)
      gsub(/%/, "/", file)
      sub(/^\//, "", file)
      fenced = 0
    }
    !/<!--/ { all = all "\n" $0 }
    /^ *```/ { finish(); fenced = !fenced; next }
    fenced { next }
    /^<!-- names: / {
      finish()
      for (i = 3; i < NF; i++) {
        sub(/\/\*$/, "", $i)
        names = names " " $i
      }
      next
    }
    /^ *$/ { finish(); next }
    /^(#|\||- |[0-9]+\. )/ { finish() }
    {
      if (note == "") where = file ":" FNR
      sub(/^ +/, "")
      note = note (note == "" ? "" : " ") $0
    }
    END { finish_file() }
  ' "$tmp/tree" "$tmp/flake" "$tmp/tracked" "$tmp"/notes/*
}

# Sets the tree to look at, and the commit on main that its branch left from.
# While a merge is being committed, that's where the merged branch did.
look_at() {
  local commits=("${1:-HEAD}")
  if [ "$1" = --cached ]; then
    tree=$(git write-tree)
    commits=(HEAD)
    ! git rev-parse --quiet --verify MERGE_HEAD >/dev/null || commits+=(MERGE_HEAD)
  else
    tree=$(git rev-parse --verify "$1^{tree}")
  fi
  base=$(git merge-base origin/main "${commits[@]}") || {
    echo "Can't tell what this branch changed without origin/main" >&2
    return 1
  }
  scan "$tree" >"$tmp/scan"
}

# Prints what the branch changed in a path, without comments, blank lines and
# the versions of pinned actions
change_to() {
  git diff-tree -p -U0 --no-renames --full-index "$base" "$tree" -- "$1" | awk '
    function show(line) {
      if (file != "") print file
      file = ""
      print line
    }
    /^diff --git / { file = $0; header = 1; hash = $0 !~ /\.(c|h|dts|md)$/; next }
    header && /^index / { index_line = $0; next }
    header && /^Binary / { show(index_line); next }
    header && /^(old|new|deleted) / { show($0); next }
    /^@@/ { header = 0; next }
    header { next }
    /^[-+][ \t]*$/ || (hash && /^[-+][ \t]*#/) { next }
    /^[-+][ \t]*(- )?uses: .*@[0-9a-f]+/ { next }
    { show($0) }
  '
}

# Prints the ID that a verdict on a path is remembered by, or nothing if the
# branch made no real change to it
verdict_id() {
  local change
  change=$(change_to "$1")
  [ -z "$change" ] || printf '%s\n%s\n' "$1" "$change" | git hash-object --stdin
}

# Prints the paths whose notes the branch's changes haven't been checked
# against. A path that's new on the branch has only new notes.
unchecked() {
  local path id
  git diff-tree -r --name-only --no-renames "$base" "$tree" >"$tmp/changed"
  awk -F '\t' '
    FILENAME == ARGV[1] {
      path = $0
      do changed[path]; while (sub(/\/[^\/]*$/, "", path))
      next
    }
    $1 == "about" && $2 in changed && !seen[$2]++ { print $2 }
  ' "$tmp/changed" "$tmp/scan" | while IFS= read -r path; do
    git cat-file -e "$base:$path" 2>/dev/null || continue
    id=$(verdict_id "$path")
    [ -z "$id" ] || grep -qxF "$id" "$verdicts" 2>/dev/null || echo "$path"
  done
}

check() {
  local path at="" status=0
  look_at "${1:-HEAD}" || return 1
  [ "${1:-HEAD}" = --cached ] || at=" --at $(git rev-parse --short "${1:-HEAD}")"
  unchecked >"$tmp/unchecked"

  if [ -s "$tmp/unchecked" ]; then
    status=2
    echo "This branch changes what these notes are about:"
    while IFS= read -r path; do
      echo
      echo "$path (git diff ${base:0:12} ${tree:0:12} -- $path)"
      awk -F '\t' -v p="$path" '$1 == "about" && $2 == p && !seen[$3]++ { print "  " $3 ": " $4 }' "$tmp/scan"
    done <"$tmp/unchecked"
    echo
    echo "Correct each note that's no longer true, and cut what the code already"
    echo "says. Then run: $self checked$at <path>..."
  fi
  if grep -q '^wrong' "$tmp/scan"; then
    [ "$status" -eq 0 ] || echo
    status=1
    echo "These notes don't match the repo:"
    awk -F '\t' '$1 == "wrong" { print "  " $2 ": " $3 }' "$tmp/scan"
  fi
  [ "$status" -ne 0 ] || echo "  Claude's notes are up to date ✓"
  return "$status"
}

checked() {
  local path at=--cached
  if [ "${1:-}" = --at ]; then
    at=${2:?name a commit}
    shift 2
  fi
  [ $# -gt 0 ] || { echo "Name the paths you checked" >&2; return 64; }
  look_at "$at"
  for path in "$@"; do
    path=${path%/}
    if ! awk -F '\t' -v p="$path" '$1 == "about" && $2 == p { found = 1 } END { exit !found }' "$tmp/scan"; then
      echo "No note is about $path" >&2
      return 1
    fi
    verdict_id "$path" >>"$verdicts"
  done
}

# The state of the notes in the working tree
notes_now() {
  { git diff-index -p HEAD -- .claude; git ls-files --others --exclude-standard -- .claude; } |
    git hash-object --stdin
}

update() {
  local report before
  if report=$(check HEAD); then return 0; fi
  before=$(notes_now)
  echo "Claude is going through the notes ..."
  claude-unattended "Check your notes on this repo against what this branch changed. For each path below, read the diff and the notes about it, and look at the code where the diff isn't enough. Change only what's no longer true, and leave a note that still holds exactly as it is. Edit only the Markdown under .claude. Run the command given for each path you went through, whether or not its notes changed. Finish with one line per note, saying what you changed or that it still holds.

$report" \
    --allowedTools Read Grep Glob "Edit(.claude/**)" "Bash(git diff *)" "Bash(git log *)" "Bash($self checked *)" || return 1
  [ "$(notes_now)" = "$before" ] || return 3
  check HEAD
}

case "${1:-}" in
  check) check "${2:-}" ;;
  checked)
    shift
    checked "$@"
    ;;
  update) update ;;
  *) sed -n '2,/^set/{/^#/p;}' "$self" >&2; exit 64 ;;
esac
