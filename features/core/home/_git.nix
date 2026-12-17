{ config, pkgs, ... }:
let
  # git newpr <branch>: start a branch for a new PR from the latest main. It
  # asks what the branch is for and keeps the answer as the branch's
  # description, which commit-msg gives Claude as the reason for the change.
  # It then runs git tidy, so obsolete branches are removed automatically
  # whenever a new one starts.
  newpr = pkgs.writeShellScript "git-newpr" ''
    set -eu
    branch=''${1:?usage: git newpr <branch>}
    git fetch origin -p
    git checkout -B "$branch" origin/main
    git branch --unset-upstream
    if [ -t 0 ]; then
      printf 'What is this branch for? (optional, Enter to skip): '
      read -r description || description=
      if [ -n "$description" ]; then
        git config "branch.$branch.description" "$description"
      fi
    fi
    ${tidy}
  '';

  # git tidy [-n]: delete local branches that are done with. That's any
  # whose remote branch is gone, or whose changes are already in main. A
  # squash merge leaves no trace of the branch's own commits in main, so
  # the branch's changes are compared as one commit. Branches checked out
  # in any worktree are kept. -n only lists what would go.
  tidy = pkgs.writeShellScript "git-tidy" ''
    set -eu
    dry=false
    [ "''${1:-}" = -n ] && dry=true
    base=origin/main
    git fetch --prune origin
    inuse=$(git worktree list --porcelain | sed -n 's|^branch refs/heads/||p')
    git for-each-ref --format='%(refname:short) %(upstream:track)' refs/heads |
      while read -r branch track; do
        [ "$branch" = main ] && continue
        printf '%s\n' "$inuse" | grep -qxF "$branch" && continue
        reason=
        if [ "$track" = "[gone]" ]; then
          reason="its remote branch is gone"
        elif git merge-base --is-ancestor "$branch" "$base"; then
          reason="merged into main"
        elif mb=$(git merge-base "$base" "$branch"); then
          squashed=$(git commit-tree "$branch^{tree}" -p "$mb" -m squash)
          case $(git cherry "$base" "$squashed") in
            -*) reason="squash-merged into main" ;;
          esac
        fi
        [ -n "$reason" ] || continue
        if $dry; then
          echo "would delete $branch ($reason)"
        else
          git branch -D "$branch" >/dev/null
          echo "deleted $branch ($reason)"
        fi
      done
  '';
in
{
  programs.git = {
    enable = true;

    settings = {
      user = {
        name = "5ysk3y";
        email = "62815243+5ysk3y@users.noreply.github.com";
      };

      alias = {
        newpr = "!${newpr}";
        ce = "!git commit --edit";
        cp = "!git cherry-pick";
        cpn = "!git cherry-pick -n";
        rm = "!git rebase main";
        st = "!git status";
        tidy = "!${tidy}";
        wl = "!git worktree list";
        wr = "!git worktree remove";
      };

      # Drop remote-tracking branches deleted upstream on every fetch
      fetch.prune = true;

      push = {
        default = "current";
        autoSetupRemote = true;
      };

      branch.autoSetupMerge = true;
      commit = {
        gpgsign = true;
      };
    };

    # Repo-local settings for this repo's checkout only. A trailing "/" in a
    # gitdir: pattern matches everything below it (git appends "**").
    includes = [
      {
        condition = "gitdir:${config.infra.host.configDir}/";
        contents = {
          core.hooksPath = ".githooks";
          commit.template = "${config.infra.host.configDir}/.github/gitmessage";
        };
      }
    ];

    signing.format = "openpgp";
  };
}
