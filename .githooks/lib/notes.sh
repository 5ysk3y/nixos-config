#!/usr/bin/env bash
# Keeps Claude's notes (the Markdown under .claude) in step with the repo.
# It works like the servers' self-report: .claude/notes.lock records the
# version of each file or folder a note was last checked against, as Git's
# own object ID, and a note is behind when the repo has a different one.
#
# The notes say what they're about by naming it in backticks:
#   `path/to/file`, `path/to/dir`  must exist, and is recorded in the lock
#   `file.nix`                     the same, if only one file has that name
#   `path/to/dir/`                 must exist, but its contents aren't followed
#   `nixpkgs-<name>`               must be a flake input
#   tracked as `<id>`              must be in an overlay-entries.nix, so the
#                                  note has to go when the workaround does
#   <!-- names: <dir>/* -->        the file must name everything in <dir>,
#                                  or with */, every top-level folder
#   yet, until, for now, currently need a date or a "tracked as"
#
# notes.sh check [--cached | <commit>]  wrong notes exit 1, ones behind exit 2
# notes.sh checked <path>...            record the staged version as checked
# notes.sh update                       have Claude go through what's behind
#
# Used by pre-commit, pre-push and the CI notes job.
set -euo pipefail

self=.githooks/lib/notes.sh
lock=.claude/notes.lock
cd "$(git rev-parse --show-toplevel)"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/notes.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# Prints what the notes in a tree refer to, one per line:
#   wrong <where> <what's wrong>
#   about <path> <object ID> <where> <the note>
scan() {
  local tree=$1 f
  git ls-tree -r -t "$tree" >"$tmp/tree"
  git show "$tree:flake.nix" >"$tmp/flake"
  git grep -h -e . "$tree" -- '*overlay-entries.nix' >"$tmp/tracked" || true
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
        print "about\t" path "\t" id[path] "\t" where "\t" note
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
      id[whole] = $3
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

# The lock in a tree as "path<TAB>object ID"
read_lock() {
  { git show "$1:$lock" 2>/dev/null || true; } | paste - - | sed $'s/\t */\t/' >"$tmp/lock"
}

# Whether anything changed between two versions but comments, blank lines and
# the versions of pinned actions
real_change() {
  git diff --no-renames -U0 "$1" "$2" | grep -E '^([-+]|Binary)' |
    grep -vE '^(--- |\+\+\+ |[-+][[:space:]]*(#|$|(- )?uses: .*@[0-9a-f]{40}))' >/dev/null
}

# Prints the paths whose notes are behind, with the ID each was checked at
behind() {
  local path old new
  awk -F '\t' '
    FILENAME == ARGV[1] { old[$1] = $2; next }
    $1 == "about" && old[$2] != $3 && !seen[$2]++ { print $2 "\t" (old[$2] ? old[$2] : "-") "\t" $3 }
  ' "$tmp/lock" "$tmp/scan" | while IFS=$'\t' read -r path old new; do
    if git cat-file -e "$old" 2>/dev/null && ! real_change "$old" "$new"; then
      continue
    fi
    printf '%s\t%s\t%s\n' "$path" "$old" "$new"
  done
}

check() {
  local tree path old new status=0
  case "${1:-HEAD}" in
    --cached) tree=$(git write-tree) ;;
    *) tree=$(git rev-parse --verify "${1:-HEAD}^{tree}") ;;
  esac
  scan "$tree" >"$tmp/scan"
  read_lock "$tree"
  behind >"$tmp/behind"

  if [ -s "$tmp/behind" ]; then
    status=2
    echo "These changed since Claude's notes on them were last checked:"
    while IFS=$'\t' read -r path old new; do
      echo
      if git cat-file -e "$old" 2>/dev/null; then
        echo "$path (git diff ${old:0:12} ${new:0:12})"
      else
        echo "$path (not checked before)"
      fi
      awk -F '\t' -v p="$path" '$1 == "about" && $2 == p && !seen[$4]++ { print "  " $4 ": " $5 }' "$tmp/scan"
    done <"$tmp/behind"
    echo
    echo "Correct each note that's no longer true, and cut what the code already"
    echo "says. Then stage the changes and run: $self checked <path>..."
  fi
  if grep -q '^wrong' "$tmp/scan"; then
    [ "$status" -eq 0 ] || echo
    status=1
    echo "These don't match the repo:"
    awk -F '\t' '$1 == "wrong" { print "  " $2 ": " $3 }' "$tmp/scan"
  fi
  [ "$status" -ne 0 ] || echo "  Claude's notes are up to date ✓"
  return "$status"
}

# Writes two lines per path, so that branches checking different paths
# merge. Paths no note mentions any more drop out.
checked() {
  local tree path
  tree=$(git write-tree)
  scan "$tree" >"$tmp/scan"
  read_lock "$tree"
  for path in "$@"; do
    path=${path%/}
    if ! awk -F '\t' -v p="$path" '$1 == "about" && $2 == p { found = 1 } END { exit !found }' "$tmp/scan"; then
      echo "No note is about $path" >&2
      return 1
    fi
    echo "$path"
  done >"$tmp/paths"
  awk -F '\t' '
    FILENAME == ARGV[1] { now[$1] = 1; next }
    FILENAME == ARGV[2] { old[$1] = $2; next }
    $1 == "about" && !seen[$2]++ {
      if ($2 in now) print $2 "\t" $3
      else if ($2 in old) print $2 "\t" old[$2]
    }
  ' "$tmp/paths" "$tmp/lock" "$tmp/scan" | LC_ALL=C sort |
    awk -F '\t' '{ print $1 "\n  " $2 }' >"$lock"
  git add "$lock"
}

update() {
  local report
  if report=$(check HEAD); then return 0; fi
  echo "Claude is going through the notes ..."
  claude-unattended "Bring your notes on this repo back in step with it. For each path below, read the diff and the notes about it, and look at the code where the diff isn't enough. Change only what's no longer true. Edit only the Markdown under .claude, and record each path you went through with the command given. Finish with one line per note, saying what you changed or that it still holds.

$report" \
    --allowedTools Read Grep Glob "Edit(.claude/**)" "Bash(git diff *)" "Bash(git log *)" "Bash($self checked *)"
}

case "${1:-}" in
  check) check "${2:-}" ;;
  checked)
    shift
    [ $# -gt 0 ] || { echo "Name the paths you checked" >&2; exit 64; }
    checked "$@"
    ;;
  update) update ;;
  *) sed -n '2,/^set/{/^#/p;}' "$self" >&2; exit 64 ;;
esac
