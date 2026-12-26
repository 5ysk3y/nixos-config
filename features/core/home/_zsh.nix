{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  # The rebuild command for this platform, minus the action, kept awake
  # until it finishes
  rebuild = inputs.self.lib.rebuild {
    inherit pkgs;
    why = "NixOS Upgrades";
  };
  rebuildCmd = "${rebuild.inhibit} sudo ${rebuild.tool}";

  # Starts attic-push-system (features/services/attic-client) without waiting for
  # it, where the host has it, so a new system reaches the cache straight
  # away rather than at the next timer.
  pushToCache =
    if pkgs.stdenv.hostPlatform.isDarwin then
      "sudo launchctl print system/org.nixos.attic-push-system >/dev/null 2>&1 && sudo launchctl kickstart system/org.nixos.attic-push-system"
    else
      "systemctl cat attic-push-system.service >/dev/null 2>&1 && sudo systemctl start --no-block attic-push-system.service";

  # The claude-code feature's setup token for commit-msg, where this host
  # has one. Its path is built into the function, not read from a session
  # variable, because terminals on gibson keep the variables from login
  # until the next one.
  claudeTokenFile = lib.attrByPath [
    "sops"
    "secrets"
    "services/claude-code/token"
    "path"
  ] "" config;
in
{
  programs.zsh = {
    enable = true;
    autosuggestion.enable = true;

    # Keeps zsh's files out of ~: .zshrc and friends in ~/.config/zsh (with
    # a ~/.zshenv that points there), history in ~/.local/share/zsh
    dotDir = "${config.xdg.configHome}/zsh";
    history.path = "${config.xdg.dataHome}/zsh/zsh_history";

    sessionVariables = {
      GNUMAKEFLAGS = "-j12";
      LESSHISTFILE = "-";
    };

    initContent = ''
      # Replaces the PROMPT of oh-my-zsh's gentoo theme to keep it short in
      # tiled terminals. Inside a git repo the path is the repo's name plus
      # any subdirectory, so every worktree reads as its main repo and the
      # branch says which one it is. Elsewhere it is the last two
      # directories. user@host only shows over SSH, and branch names past
      # 30 characters are cut short with an ellipsis.
      _prompt_dir_update() {
        local top common dir
        if top=$(git rev-parse --show-toplevel 2>/dev/null) \
          && common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
          dir=''${''${common%/.git}:t}''${''${PWD:A}#$top}
        else
          dir=''${(%):-%2~}
        fi
        _prompt_dir=''${dir//\%/%%}
      }
      add-zsh-hook precmd _prompt_dir_update

      +vi-short-branch() {
        (( ''${#hook_com[branch]} > 30 )) && hook_com[branch]="''${hook_com[branch][1,29]}…"
      }
      zstyle ':vcs_info:git*+set-message:*' hooks untracked-git short-branch

      if [[ -n $SSH_CONNECTION ]]; then
        _prompt_host='%(!..%n@)%m '
      fi
      PROMPT='%B%(!.%F{red}.%F{green})''${_prompt_host}%F{blue}''${_prompt_dir} ''${vcs_info_msg_0_}%F{blue}%(!.#.$)%k%b%f '

      vim() {
        emacsclient -t "$@"
      }

      bindkey -M viins '\e.' insert-last-word

      # rebuild [action] [args...]: run this host's config with any rebuild
      # action (switch, boot, build, test, ...), defaulting to switch.
      # Extra args are passed through. The flake is the git checkout the
      # shell is in, when it has a flake.nix, so a worktree can be tested
      # in place. Anywhere else it is ${config.infra.host.configDir}.
      # After a switch or test, the new system is pushed to attic.
      rebuild() {
        local action="''${1:-switch}"
        (( $# )) && shift
        local dir
        dir=$(git rev-parse --show-toplevel 2>/dev/null)
        [[ -n $dir && -f $dir/flake.nix ]] || dir='${config.infra.host.configDir}'
        print -P "%F{blue}rebuild:%f $action from $dir"
        ${rebuildCmd} "$action" --flake "$dir#${config.infra.host.hostname}" --show-trace "$@" || return
        if [[ $action == (switch|test) ]]; then
          ${pushToCache} || true
        fi
      }

      # commit-msg [--amend|-a] ["intent"]: have Claude fill in
      # .github/gitmessage for the staged changes, open it in the editor, and
      # credit Claude with one Co-authored-by trailer. Only commits made this
      # way get the trailer. The intent says in your words why you made the
      # change, and commit-msg asks for it if you don't give one. The branch's
      # description (git newpr asks for it) is there for the commits it
      # explains. If the staged changes look like several commits, it suggests
      # how to split them and asks whether to carry on.
      #
      # commit-msg --edits: show what I changed in the last 20 drafts, to see
      # what the commit rules or their examples still get wrong.
      commit-msg() {
        local amend=false intent="" purpose="" branch
        local drafts='${config.xdg.stateHome}/commit-msg'
        while (( $# )); do
          case $1 in
            --edits)
              local d
              for d in "$drafts"/*(N/om[1,20]); do
                cmp -s "$d/draft" "$d/committed" && continue
                git --no-pager diff --no-index --word-diff=color "$d/draft" "$d/committed" | tail -n +6
                echo
              done
              return 0
              ;;
            --amend|-a) amend=true ;;
            *) intent=$1 ;;
          esac
          shift
        done
        if [[ -z $intent ]] && branch=$(git symbolic-ref --quiet --short HEAD); then
          purpose=$(git config "branch.$branch.description")
        fi

        if $amend && ! git rev-parse --verify HEAD >/dev/null 2>&1; then
          echo "commit-msg --amend: no existing commit to amend" >&2
          return 1
        fi
        if ! $amend && git diff --cached --quiet; then
          echo "commit-msg: nothing staged" >&2
          return 1
        fi

        # The diff can't show why I made the change, so ask
        if ! $amend && [[ -z $intent && -t 0 ]]; then
          [[ -n $purpose ]] && print -r -- "This branch: $purpose"
          read -r "intent?Why this change? (rough notes will do, Enter to skip) "
        fi

        local template template_path task context diff msg tmpfile
        local trailer='Co-authored-by: Claude <noreply@anthropic.com>'
        local -a rules
        template_path=$(git config commit.template)
        template_path="''${template_path/#\~/$HOME}"
        template=$(cat "$template_path")

        # The style itself is in the claude-code feature's
        # rules.commit-messages, which claude -p loads as a user rule. These
        # are only the mechanics of filling in the template.
        rules=(
          "Fill in the commit message template below for the staged changes, following the commit message rules you've been given. Output only the commit message, as plain text: no preamble, no code fences around it, and no trailers such as Co-authored-by (one is added for you)."
          "- For the scope, reuse one from the recent subjects below where it fits, and leave out the scope and its parentheses if none does."
          "- If the context starts with the author's intent, that is the reason for the change. If it starts with what the branch is for, that covers all of the branch's commits: use it only if it explains these changes, and ignore it otherwise."
          "- Put one blank line after the subject and between sections, and wrap every body line at 72 characters. When a bullet wraps, indent the continuation by 2 spaces."
          "- Write each section heading (Why:, What:, Notes:) as plain text on a line of its own, without the template's # markers, and leave out sections you don't need and the template's comment lines."
        )

        # An amend adds to a commit that already has its purpose
        if ! $amend; then
          rules+=("- If the staged changes serve separate purposes, so that each part would make sense and could be reverted by itself, write the message for all of them as usual, then a line reading only SPLIT:, then one line per commit you suggest, as its subject followed by its files in brackets. Changes that need each other, and small fixes made along the way, belong in one commit. Leave SPLIT: out when one commit is right, which it usually is.")
        fi

        # flake.lock's diff is all hashes; --stat still lists the file
        diff=$(git diff --cached -- . ':(exclude)flake.lock')

        if $amend; then
          task="This is an amend: the diff below is being folded into the existing commit shown as 'Previous commit message'. Update that message to describe the commit as a whole after the amend: add to What only for new behaviour the Why doesn't cover, and only adjust Why/Notes if the new changes affect the rationale or caveats. Don't discard accurate parts of the original message just to sound different."
          context=$(printf 'Previous commit message (being amended):\n%s\n\nNewly staged changes to fold in:\nStaged files:\n%s\n\nDiff:\n%s' \
            "$(git log -1 --pretty=%B)" \
            "$(git diff --cached --stat)" \
            "$diff")
        else
          task="Suggest a commit message for these changes."
          context=$(printf 'Staged files:\n%s\n\nDiff:\n%s' \
            "$(git diff --cached --stat)" \
            "$diff")
        fi
        # Without the (#123) GitHub appends on merge, so Claude doesn't copy it
        context=$(printf 'Recent commit subjects:\n%s\n\n%s' \
          "$(git log -20 --format=%s 2>/dev/null | sed -E 's/ \(#[0-9]+\)$//')" \
          "$context")
        if [[ -n $intent ]]; then
          context=$(printf "Author's intent, in their words:\n%s\n\n%s" "$intent" "$context")
        elif [[ -n $purpose ]]; then
          context=$(printf "What the branch is for, in the author's words:\n%s\n\n%s" "$purpose" "$context")
        fi

        # The claude-code feature's setup token, where this host has one.
        # Only this call gets it, so interactive sessions keep their login.
        local token_file=${lib.escapeShellArg claudeTokenFile}
        local -a claude_env=()
        if [[ -n $token_file && -r $token_file ]]; then
          claude_env=("CLAUDE_CODE_OAUTH_TOKEN=$(<$token_file)")
        fi

        if ! msg=$(printf '%s' "$context" \
          | env "''${claude_env[@]}" claude -p "$task"$'\n\n'"''${(F)rules}"$'\n\n'"$template" \
            --tools "" --no-session-persistence); then
          echo "commit-msg: claude failed" >&2
          if (( ''${#claude_env} )); then
            echo "commit-msg: if the setup token has expired, run claude setup-token and replace services/claude-code/token in sops" >&2
          fi
          return 1
        fi
        # Claude's suggested split comes off the end of the message
        local split
        split=$(awk 'f; /^SPLIT:$/{f=1}' <<< "$msg")
        msg=$(awk '/^SPLIT:$/{exit} 1' <<< "$msg")
        if [[ -n $split ]]; then
          print -r -- "commit-msg: this looks like more than one commit:"$'\n'"$split" >&2
          if [[ -t 0 ]] && ! read -q "?Commit it all as one anyway? [y/N] "; then
            echo
            echo "commit-msg: nothing committed; your changes are still staged" >&2
            return 1
          fi
          echo
        fi
        # One trailer, added below as its own paragraph, whatever Claude wrote
        msg=$(grep -viE '^co-authored-by:.*noreply@anthropic\.com' <<< "$msg" | git stripspace)
        if [[ -z $msg ]]; then
          echo "commit-msg: claude returned no message" >&2
          return 1
        fi

        tmpfile=$(mktemp /tmp/COMMIT_EDITMSG.XXXXXX)
        printf '%s\n\n%s\n\n# Template reference:\n%s\n' "$msg" "$trailer" \
          "$(sed 's/^/# /' <<< "$template")" > "$tmpfile"

        local before=$(git rev-parse --quiet --verify HEAD) after
        if $amend; then
          git commit --amend -e -F "$tmpfile"
        else
          git commit -e -F "$tmpfile"
        fi
        rm -f "$tmpfile"

        # Keep the draft beside what I committed, for commit-msg --edits
        after=$(git rev-parse --quiet --verify HEAD)
        [[ $after != "$before" ]] || return 1
        mkdir -p "$drafts/$after"
        print -r -- "$intent" > "$drafts/$after/reason"
        print -r -- "$msg" > "$drafts/$after/draft"
        git log -1 --format=%B | grep -viE '^co-authored-by:.*noreply@anthropic\.com' | git stripspace > "$drafts/$after/committed"
      }
    '';

    shellAliases = {
      build-nix = "nix-build -E 'with import <nixpkgs> {}; callPackage ./default.nix {}'";
      less = "bat";
      ll = "ls -lash";
      ls = "ls --color";
    }
    # GNU ps and shred, which macOS doesn't have
    // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
      cpu_usage = "ps -eo pid,ppid,%mem,%cpu,cmd --sort=-%cpu | head";
      mem_usage = "ps -eo pid,ppid,%mem,%cpu,cmd --sort=-%mem | head";
      shred = "shred -zfu";
    };

    oh-my-zsh = {
      enable = true;
      theme = "gentoo";
      plugins = [
        "sudo"
        "git"
        "vi-mode"
        "git-auto-fetch"
      ];
    };
  };
}
