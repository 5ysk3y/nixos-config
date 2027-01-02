# Claude Code, CLI and the desktop app's Code tab alike: both read
# ~/.claude/settings.json, written here read-only, so a session can't
# loosen these rules for itself.
#
# Secrets are hidden two ways:
#   - permissions.deny Read/Edit rules stop Claude's file tools, and shell
#     commands it recognises (cat, head, sed, redirections...).
#   - the Bash sandbox, which adds every Read deny rule to its denyRead
#     list, blocks the same paths for every process a sandboxed command
#     starts, scripts included.
# Neither covers a command you approve to run outside the sandbox, so read
# such prompts before allowing them.
{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
  inherit (config.home) homeDirectory;
  inherit (config.xdg)
    cacheHome
    configHome
    dataHome
    stateHome
    ;
  appSupport = "${homeDirectory}/Library/Application Support";
  qutebrowserData = lib.attrByPath [ "features" "home" "qutebrowser" "dataDir" ] null config;

  # Directories holding secrets, keys or credentials, and everything in them
  secretDirs = [
    # sops: the age key that decrypts all of nix-secrets, the sops CLI's own
    # key location, and Home Manager's decrypted secrets (symlinks into the
    # runtime directory below)
    (dirOf config.infra.host.age.keyFile)
    "${configHome}/sops"
    "${configHome}/sops-nix"

    # pass's store and the main store's private key (synced by Syncthing)
    "${dataHome}/pass"
    "${config.infra.host.syncthingPath}/Files/nix/gnupg"
    # gpg's own private keys. Signing still works, as gpg-agent runs as a
    # user service outside the sandbox and reads them itself.
    "${homeDirectory}/.gnupg/private-keys-v1.d"

    # rbw (Bitwarden CLI): its config, vault cache and agent
    "${configHome}/rbw"
    "${cacheHome}/rbw"
    "${dataHome}/rbw"
  ]
  ++ lib.optionals isLinux [
    # sops-nix: system secrets, and Home Manager's decrypted secrets
    "/run/secrets"
    "/run/secrets.d"
    "/run/secrets-for-users"
    "/run/user/${toString osConfig.users.users.${config.infra.host.username}.uid}/secrets.d"

    # Syncthing's device key and API key (copied there from sops)
    "${stateHome}/syncthing"

    # Login sessions and tokens: desktop keyring (Claude Desktop's sign-in
    # lives here), Bitwarden, messaging apps
    "${dataHome}/keyrings"
    "${configHome}/Bitwarden"
    "${configHome}/Signal"
    "${configHome}/discord"
  ]
  ++ lib.optionals isDarwin [
    # rbw's config, vault cache and agent logs: macOS's own directories
    "${appSupport}/rbw"
    "${homeDirectory}/Library/Caches/rbw"

    "${appSupport}/Syncthing"
    "${appSupport}/Bitwarden"
    "${appSupport}/Signal"
    "${appSupport}/discord"
  ]
  # qutebrowser's profile, with its sign-ins and cookies
  ++ lib.optional (qutebrowserData != null) qutebrowserData;

  # Single files holding credentials
  secretFiles = [
    # jellyfin-mpv-shim's login, written by sops (features/apps/media)
    "${configHome}/jellyfin-mpv-shim/cred.json"
    # attic's config, where `attic login` writes the token in plaintext on
    # a host without the attic-client feature's own config
    "${configHome}/attic/config.toml"
    # Claude Code's own OAuth credentials
    "${homeDirectory}/.claude/.credentials.json"
    # Shell history: anything ever typed or pasted at a prompt
    "${dataHome}/zsh/zsh_history"
  ];

  # Readable, but not writable: changing these would let a session widen
  # its own access (SSH and GPG config, known_hosts, trust)
  protectedDirs = [
    "${homeDirectory}/.ssh"
    "${homeDirectory}/.gnupg"
  ];

  # Permission rules take absolute paths as //path; every path above starts
  # with /, so prefixing one more makes it absolute
  dirRule = tool: dir: "${tool}(/${dir}/**)";
  fileRule = tool: file: "${tool}(/${file})";
in
{
  # A one-year token from claude setup-token, for claude-unattended below
  sops.secrets."services/claude-code/token" = { };

  # claude -p with that token, as the normal login runs out. For commit-msg
  # (features/core/home/_zsh.nix) and .githooks/lib/notes.sh. Only these
  # calls get the token, so other sessions keep their own login.
  home.packages = [
    (pkgs.writeShellScriptBin "claude-unattended" ''
      token=${lib.escapeShellArg config.sops.secrets."services/claude-code/token".path}
      if [ -r "$token" ]; then
        CLAUDE_CODE_OAUTH_TOKEN="$(<"$token")"
        export CLAUDE_CODE_OAUTH_TOKEN
      fi
      claude -p "$@" && exit
      status=$?
      echo "claude-unattended: if the setup token has expired, run claude setup-token and replace services/claude-code/token in sops" >&2
      exit "$status"
    '')

    # nix eval without the nix-daemon, whose socket the Bash sandbox blocks.
    # Staying in the sandbox keeps the secrets above out of reach, even of
    # --impure. What's evaluated is kept in memory, and inputs already in
    # /nix/store are read from there.
    (pkgs.writeShellScriptBin "nix-eval" ''
      set -euo pipefail
      # The sandbox puts an unreadable device at .gitmodules in a repo
      # without one, and Nix won't read a git flake past it. Evaluate a copy
      # of the tracked files there instead.
      if root=$(git rev-parse --show-toplevel 2>/dev/null) && [ -c "$root/.gitmodules" ]; then
        prefix=$(git rev-parse --show-prefix)
        copy=$(mktemp -d)
        trap 'rm -rf "$copy"' EXIT
        cd "$root"
        git ls-files -z | while IFS= read -r -d "" file; do
          if [ -e "$file" ] || [ -L "$file" ]; then printf '%s\0' "$file"; fi
        done | xargs -0 cp -P --parents -t "$copy"
        cd "$copy/$prefix"
      fi
      nix eval \
        --extra-experimental-features read-only-local-store \
        --store 'dummy://?read-only=false' \
        --substituters 'local?read-only=true&trusted=true' \
        "$@"
    '')
  ];

  # claude-code itself comes from the claude-code-nix overlay, applied by
  # this feature's nixos/darwin modules (see default.nix) via the system
  # profiles. Its wrapper puts bubblewrap and socat, the sandbox's Linux
  # dependencies, on PATH.
  programs = {
    # Claude Code's record of the files a session writes, which it keeps
    # in each repo's .claude directory
    git.ignores = [ "**/.claude/.cc-writes/" ];

    claude-code = {
      enable = true;

      # Live lookups of NixOS, Home Manager and nix-darwin options and
      # nixpkgs packages, so option and attribute names aren't guessed
      mcpServers.nixos = {
        type = "stdio";
        command = lib.getExe pkgs.mcp-nixos;
      };

      # Diagnostics after edits and symbol navigation in .nix files
      lspServers.nixd = {
        command = lib.getExe pkgs.nixd;
        extensionToLanguage.".nix" = "nix";
      };

      # Loaded in every local session, whatever the repo, and by the
      # claude -p call in commit-msg (features/core/home/_zsh.nix), which
      # adds only the mechanics of filling in the template. This is the
      # one place the commit style lives.
      rules.commit-messages = ''
        # Commit messages and PR descriptions

        These are my commits in my own repos. I read them months later to
        find out why I did something, so a message has to make sense by
        itself, without the diff. Write it the way I'd explain the change
        to a friend who knows the repo: whole sentences that follow on from
        each other, in plain words, with "I" and "my" where they fit. PR
        descriptions follow the same style.

        ## Subject

        type(scope): summary. The repo's commit template says when to use
        each type: pick it by what the change does, not by the files it
        touches. The summary says what the change does, in the imperative
        and starting lowercase: "stop the fans showing rainbow RGB on wake".
        Keep it to 65 characters where you can and 72 at most, as GitHub
        adds the PR number when it merges.

        ## Why

        Say what's wrong or missing without this change, in the present
        tense, as if the commit hasn't been made yet. Then say what it does
        about it. One sentence is often enough, and a bigger change can take
        a paragraph or two. The diff already holds the details, so include
        only the ones the reason depends on, one idea to a sentence.

        The reason comes from me: what I've said in this session, the
        intent I gave commit-msg, or the branch's description
        (`git config branch.<name>.description`) where it explains this
        commit. What I give you is often rough notes, so build the Why
        around my point, but put it in natural words and leave out asides.
        If I haven't given a reason and the change doesn't make it plain,
        ask me. If you can't ask, describe the problem the change fixes and
        stop there, because a guessed reason would mislead me later.

        ## What

        For anything else in the commit that would surprise me, such as a
        side fix. Write each bullet as a command that says what behaves
        differently. Most commits don't need a What.

        ## Notes

        For a step I have to take before or after switching. Most commits
        don't have one.

        ## Links

        Write other changes in words ("the earlier HYPRLAND_NO_RT
        workaround", "nixpkgs PR 586820"), because GitHub turns #123,
        owner/repo#123 and links to PRs, issues or commits into
        cross-references on the target.

        ## Examples

        Four commits of different kinds and sizes. Match their voice, not
        their wording or length.

        <examples>
        <example>
        fix(doomemacs): make the current line number stand out

        Why:
        Make the current line number green and bold so it's easier to spot.
        </example>
        <example>
        fix(apps): make qutebrowser block pages with bad TLS certificates

        Why:
        By default, qutebrowser asks what to do when a page's TLS certificate
        is invalid and only blocks third-party content outright. That prompt
        makes it easy to click through a certificate error and load a page
        that may be intercepted. Setting content.tls.certificate_errors to
        block refuses these pages without asking.
        </example>
        <example>
        fix(hypr): only ask for a key touch while a display is on

        Why:
        The lock screen, when initiated, continues to prompt for touch on my
        security key after the displays turn off. Only start a request while
        Hyprland reports a display as on, and cancel it when the last one
        goes off.

        What:
        - Treat a failed hyprctl query as "on", so the key still works if
          the check breaks
        - Ignore the kernel's dpms attribute, which reads Off on NVIDIA
          hardware, even with the displays on
        </example>
        <example>
        fix(servers): let the servers fetch from the attic cache directly

        Why:
        My VLAN configuration stops the servers from reaching the reverse
        proxy that serves attic.home.arpa, so the attic cache doesn't work for
        them. Point them at attic's own address on port 8080 instead, and let
        each of them through its firewall. That's plain HTTP, which is fine
        here because Nix checks the cache's signatures.

        Notes:
        - Deploy attic before the other servers, as it refuses their requests
          until its new allowlist is in place.
        - Add any new server's address to the allowlist in
          features/servers/attic-server, or it won't reach the cache.
        </example>
        </examples>
      '';

      settings = {
        # The credit commit-msg gives (features/core/home/_zsh.nix), without
        # the model name that Claude Code adds by default
        attribution.commit = "Co-authored-by: Claude <noreply@anthropic.com>";

        permissions.deny =
          map (dirRule "Read") secretDirs
          ++ map (dirRule "Edit") secretDirs
          ++ map (fileRule "Read") secretFiles
          ++ map (fileRule "Edit") secretFiles
          ++ map (dirRule "Edit") protectedDirs;

        sandbox = {
          enabled = true;
          # Refuse to start rather than quietly run commands unsandboxed
          failIfUnavailable = true;
          # Nix's evaluation and download caches, which nix-eval writes to
          filesystem.allowWrite = [ "~/.cache/nix" ];
          # Nothing is excluded from the sandbox: nix-eval above works inside
          # it. Commands that need the nix-daemon, such as nix build, nix
          # flake check and nix fmt, have to ask to run outside it.
        };

        # Context for auto mode's classifier. Kept to what it needs to judge
        # an action: the rest of this setup stays out of a public repo.
        # "$defaults" keeps the built-in template and its rules.
        autoMode = {
          environment = [
            "$defaults"
            "**Trusted repo**: ${config.infra.host.configDir}, whose origin (github.com:5ysk3y/nixos-config) is the only remote to push to"
            "**Repository visibility**: public, so any push is publishing. Never commit secrets or private details about this setup"
            "**Default / protected branches**: `main` is protected. Changes reach it through pull requests with signed commits"
          ];
          soft_deny = [
            "$defaults"
            "Bash(rm:*) under ${config.infra.host.configDir} when targeting files outside a known-transient build/result path — irreversible local destruction risk"
          ];
        };
      };
    };
  };
}
