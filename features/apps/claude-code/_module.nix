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
    # lives here), browser profile, Bitwarden, messaging apps
    "${dataHome}/keyrings"
    "${dataHome}/qutebrowser"
    "${configHome}/Bitwarden"
    "${configHome}/Signal"
    "${configHome}/discord"
  ]
  ++ lib.optionals isDarwin [
    # rbw's config, vault cache and agent logs: macOS's own directories
    "${appSupport}/rbw"
    "${homeDirectory}/Library/Caches/rbw"

    "${appSupport}/Syncthing"
    "${appSupport}/qutebrowser"
    "${appSupport}/Bitwarden"
    "${appSupport}/Signal"
    "${appSupport}/discord"
  ];

  # Single files holding credentials
  secretFiles = [
    # jellyfin-mpv-shim's login, written by sops (features/apps/media)
    "${configHome}/jellyfin-mpv-shim/cred.json"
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
  # A one-year token from claude setup-token, for the unattended claude -p
  # call in commit-msg (features/core/home/_zsh.nix). It's exposed as a
  # file path, not the token, so other sessions keep their own login.
  sops.secrets."services/claude-code/token" = { };
  home.sessionVariables.CLAUDE_CODE_OAUTH_TOKEN_FILE =
    config.sops.secrets."services/claude-code/token".path;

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

      # Loaded in every local session, whatever the repo
      rules.commit-messages = ''
        # Commit messages and PR descriptions

        - Never link or reference PRs or issues in a way GitHub turns into a
          link: no `#123`, no `owner/repo#123`, no `GH-123`, and no github.com
          URLs to PRs, issues or commits. Each one adds a cross-reference to
          the target and makes noise.
        - When the history matters, describe it in words ("the earlier
          HYPRLAND_NO_RT workaround") or name an upstream change in plain text
          with no `#` ("nixpkgs PR 586820").
        - The `(#123)` GitHub appends to a squash-merged subject is fine:
          GitHub adds it, so don't write it yourself.

        ## Style

        - Write for someone who hasn't read the diff: say what a thing is
          before what was wrong with it, and don't leave them to connect
          the dots.
        - Frame the commit around why the user made the change. Take it
          from what they asked for in the conversation, or from the branch's
          description (`git config branch.<name>.description`), in their
          words where they fit. The diff only says what changed. State it
          as the reason, never as "the user wanted".
        - Why is one to three sentences, 50 words at most. A typo, rename
          or one-line fix gets one sentence. Give the problem, then its
          cause if it isn't obvious, then the fix.
        - Name the fix directly ("Setting X to block refuses these pages")
          rather than opening with "This change". Use "This change" at most
          once, and only when nothing plainer fits.
        - End on the fix. Don't add a closing clause that restates the
          problem as solved ("..., which removes the warning").
        - These are the user's own commits, so "I" and "my" are fine where
          they read naturally.
        - The shape of a good Why, from this repo: "By default, qutebrowser
          asks what to do when a page's TLS certificate is invalid. That
          prompt makes it easy to click through a certificate error and
          load a page that may be intercepted. Setting
          content.tls.certificate_errors to block refuses these pages
          without asking." Follow its shape, not its words.
        - Keep the Why on the goal. Include a detail only if the reader
          needs it to see why the fix works. Which files, units or
          commands changed belongs in What.
        - Write the Why the way you'd say it to a colleague, not as a
          summary of facts gathered from the diff.
        - The subject's summary is a plain English phrase saying what the
          change does for the user, not how it works.
        - Side fixes go in What as bullets, not in Why.
        - Plain words. Don't join clauses with colons or semicolons.
        - What has at most six bullets, ideally one line each: the option,
          file or package, then the change in plain words. Put one file's
          changes in one bullet, and leave out a bullet that only restates
          the Why.
        - Never use: therefore, essentially, actually, simply, just,
          directly, successfully, accordingly, fully, ensure, robust,
          seamless, leverage, streamline, "in order to", "which means".
        - Call each thing by its plain, usual name, or by the actual
          option, unit or file name. Don't make up labels or borrow
          informal ones from code comments.
        - Every word must be technically accurate and every sentence
          grammatical. Leave out words that hint at a contrast the message
          doesn't explain, such as "itself", "now" or "again".
        - Leave out anything a reader would delete: how the change was
          verified, internal mechanics, restatements.
        - Notes holds only a real caveat for before or after switching (a
          manual step, a breaking change), in a sentence or two. Leave it
          out otherwise. How to check a service is running is not one.
      '';

      settings = {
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
          # The Nix evaluation cache, which nix eval and nix build write to
          filesystem.allowWrite = [ "~/.cache/nix" ];
          # Evaluating or building this repo's flake can't work sandboxed on
          # Linux: the seccomp filter blocks the nix-daemon's Unix socket, and
          # the placeholder the sandbox mounts over the protected .gitmodules
          # breaks git flake fetching. These run unsandboxed (builds are
          # still sandboxed by the daemon) but keep their permission prompts.
          # `nix run` and `nix develop` are left out: they execute code.
          excludedCommands = [
            "nix eval *"
            "nix build *"
            "nix flake check *"
            "nix flake show *"
            "nix flake metadata *"
            "nix fmt *"
          ];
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
