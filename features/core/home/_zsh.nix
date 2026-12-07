{
  config,
  lib,
  pkgs,
  ...
}:
let
  # The rebuild command for this platform, minus the action. On NixOS it
  # runs under systemd-inhibit so the machine can't suspend or shut down
  # mid-activation.
  rebuildCmd =
    if pkgs.stdenv.hostPlatform.isDarwin then
      "sudo darwin-rebuild"
    else
      "systemd-inhibit --no-pager --no-legend --mode=block --who='${config.infra.host.username}' --why='NixOS Upgrades' sudo nixos-rebuild";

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
      # change. Without one, the branch's description (git newpr asks for
      # it) stands in.
      commit-msg() {
        local amend=false intent="" branch
        while (( $# )); do
          case $1 in
            --amend|-a) amend=true ;;
            *) intent=$1 ;;
          esac
          shift
        done
        if [[ -z $intent ]] && branch=$(git symbolic-ref --quiet --short HEAD); then
          intent=$(git config "branch.$branch.description")
        fi

        if $amend && ! git rev-parse --verify HEAD >/dev/null 2>&1; then
          echo "commit-msg --amend: no existing commit to amend" >&2
          return 1
        fi
        if ! $amend && git diff --cached --quiet; then
          echo "commit-msg: nothing staged" >&2
          return 1
        fi

        local template template_path task context diff msg tmpfile
        local trailer='Co-authored-by: Claude <noreply@anthropic.com>'
        local -a rules
        template_path=$(git config commit.template)
        template_path="''${template_path/#\~/$HOME}"
        template=$(cat "$template_path")

        rules=(
          "Fill in the commit message template below for the staged changes. Output only the commit message, as plain text: no preamble, no code fences around it, and no trailers such as Co-authored-by (one is added for you)."
          ""
          "Subject line: type(scope): summary"
          "- type is one of the template's types."
          "- scope is the host name, the features/ directory name, or the repo area (flake, ci, bootstrap, pkgs, githooks). Reuse a scope from the recent subjects below where one fits; leave out the scope and its parentheses if none does."
          "- Imperative mood, lowercase first letter, no full stop."
          "- The summary is a plain English phrase that reads naturally after 'This commit will'. Say what the change does for the user, not how it works (e.g. 'keep the laptop awake while it is plugged in')."
          "- Aim for 65 characters or fewer, and never more than 72 in total: GitHub adds the PR number when merging."
          ""
          "Body: one blank line after the subject, every line wrapped at 72 characters, and one blank line between sections. Put each section heading (Why:, What:, Notes:) on a line of its own, as plain text without the template's # markers, with the section's text starting on the next line. Leave out the template's comment lines."
          "- Why: one to three sentences, about 40 words and never more than 50. A typo, rename or one-line fix gets one sentence. Say what was wrong or missing and why it matters, then what the change does about it. Side fixes don't belong here: they're bullets in What."
          "- Order the sentences problem, cause (only when it isn't obvious), fix, so each one follows from the one before. Name the fix directly, as in 'Setting content.tls.certificate_errors to block refuses these pages', rather than opening with 'This change'. Use 'This change' at most once, and only when nothing plainer fits."
          "- End on the fix. Don't add a closing clause that restates the problem as solved, such as ', which removes the warning' or ', so the run stays green'."
          "- These are the author's own commits, so 'I' and 'my' are fine where they read naturally."
          "- Two Whys from this repo, to match in tone. Follow their shape, not their words, and aim shorter than the first."
          "  'By default, qutebrowser asks what to do when a page's TLS certificate is invalid and only blocks third-party content outright. That prompt makes it easy to click through a certificate error and load a page that may be intercepted. Setting content.tls.certificate_errors to block refuses these pages without asking.'"
          "  'The gitleaks job only ran when the changes filter flagged a CI-relevant change, so docs-only PRs skipped the scan. A skipped job still reports success as a required check, so a secret pasted into a README could merge without being scanned.'"
          "- Keep the Why on the goal. Include a detail only if the reader needs it to see why the fix works. Which files, units or commands changed belongs in What."
          "- Write it the way you'd say it to a colleague, not as a summary of facts gathered from the diff."
          "- What: at most six bullets, one line each where possible: the option, file or package, then the change in plain words. Put all of one file's changes in one bullet rather than repeating its name. Leave out a bullet that only restates the Why, and leave the section out when nothing is left. When a bullet wraps, indent the continuation by 2 spaces so it lines up under the text."
          "- Notes: only what someone needs to know before or after switching, in a sentence or two. Only suggest checks that apply to this repo's hosts. Leave it out unless there's a real caveat: a manual step, a breaking change or something that behaves differently after switching. How to check a service is running is not one."
          ""
          "Style:"
          "- If the context starts with the author's intent, that is why they made the change. Base the subject and Why on it, in their words where they fit, rather than on your own reading of the diff. The diff only tells you what changed. State it as the reason for the change. Never write 'the author wanted' or 'the user asked'."
          "- Write for someone who hasn't read the diff: say what a thing is before what was wrong with it, and let them follow along without connecting the dots themselves."
          "- Plain words. Don't join clauses with colons or semicolons."
          "- Be brief. Leave out anything a reader would delete: how the change was verified, internal mechanics they don't need, restatements."
          "- Don't say the same thing in Why and What."
          "- Never use these words or phrases: therefore, essentially, actually, simply, just, directly, successfully, accordingly, fully, ensure, robust, seamless, leverage, streamline, in order to, which means, as expected."
          "- Describe only what the diff does: don't present code it leaves unchanged as changed, in the subject or the body."
          "- Call each thing by its plain, usual name, or by the actual option, unit or file name. Don't make up labels, and don't borrow informal ones from code comments: say 'the blue', not 'the desk colour'."
          "- Every word must be technically accurate. Leave out words that hint at a contrast or a history the message doesn't explain, such as 'itself', 'now' or 'again'. Keep one only if the sentence says what it contrasts with (e.g. 'the server sets the blue at startup, replacing the Hyprland command')."
          "- Every sentence and bullet must be grammatical, correct English. Read each one on its own before answering."
          "- Never reference PRs, issues or commits in a form GitHub links: no #123, no owner/repo#123, no GitHub URLs, even when the recent subjects or the diff contain them. Describe earlier changes in words, or name an upstream change as plain text without a # (e.g. nixpkgs PR 586820)."
        )

        # flake.lock's diff is all hashes; --stat still lists the file
        diff=$(git diff --cached -- . ':(exclude)flake.lock')

        if $amend; then
          task="This is an amend: the diff below is being folded into the existing commit shown as 'Previous commit message'. Update that message to describe the commit as a whole after the amend: extend the What bullets for the new changes, and only adjust Why/Notes if the new changes affect the rationale or caveats. Don't discard accurate parts of the original message just to sound different."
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
        fi

        # The claude-code feature's setup token, where this host has one.
        # Only this call gets it, so interactive sessions keep their login.
        local token_file=${lib.escapeShellArg claudeTokenFile}
        local -a claude_env=()
        if [[ -n $token_file && -r $token_file ]]; then
          claude_env=("CLAUDE_CODE_OAUTH_TOKEN=$(<$token_file)")
        fi

        if ! msg=$(printf '%s' "$context" \
          | env "''${claude_env[@]}" claude -p "$task"$'\n\n'"''${(F)rules}"$'\n\n'"$template"); then
          echo "commit-msg: claude failed" >&2
          if (( ''${#claude_env} )); then
            echo "commit-msg: if the setup token has expired, run claude setup-token and replace services/claude-code/token in sops" >&2
          fi
          return 1
        fi
        # One trailer, added below as its own paragraph, whatever Claude wrote
        msg=$(grep -viE '^co-authored-by:.*noreply@anthropic\.com' <<< "$msg" | git stripspace)
        if [[ -z $msg ]]; then
          echo "commit-msg: claude returned no message" >&2
          return 1
        fi

        # Claude can't count words as it writes, so a Why over the limit
        # .githooks/commit-msg warns about goes back once to be cut down
        local why_words shorter
        why_words=$(awk '/^Why:/{f=1;next} /^(What|Notes):/{f=0} f' <<< "$msg" | wc -w)
        if (( why_words > 50 )); then
          echo "commit-msg: Why is $why_words words, asking Claude to cut it to 50" >&2
          if shorter=$(printf '%s' "$msg" \
            | env "''${claude_env[@]}" claude -p "The commit message below has a Why section of $why_words words. Rewrite only the Why to 50 words or fewer, keeping its meaning, its order of problem then fix, and its wrapping at 72 characters. Leave every other line exactly as it is. Output only the whole commit message, as plain text with no preamble or code fences.") \
            && shorter=$(grep -viE '^co-authored-by:.*noreply@anthropic\.com' <<< "$shorter" | git stripspace) \
            && [[ -n $shorter ]]; then
            msg=$shorter
          else
            echo "commit-msg: couldn't shorten the Why, keeping it as written" >&2
          fi
        fi

        tmpfile=$(mktemp /tmp/COMMIT_EDITMSG.XXXXXX)
        printf '%s\n\n%s\n\n# Template reference:\n%s\n' "$msg" "$trailer" \
          "$(sed 's/^/# /' <<< "$template")" > "$tmpfile"

        if $amend; then
          git commit --amend -e -F "$tmpfile"
        else
          git commit -e -F "$tmpfile"
        fi

        rm -f "$tmpfile"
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
