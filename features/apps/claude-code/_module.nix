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
  # call in commit-msg (features/core/home/_zsh.nix), which reads it from
  # this secret's path. Only that call gets it, so other sessions keep
  # their own login.
  sops.secrets."services/claude-code/token" = { };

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

        These are my commits in my own repos. Whoever reads them later
        knows the repo, so write the way I would: plain and direct, "I"
        and "my" where they fit, and only as long as the change needs. PR
        descriptions follow the same style.

        ## Subject

        type(scope): summary, as the repo's commit template sets out. The
        summary says what the change does, in the imperative and starting
        lowercase: "stop the fans showing rainbow RGB on wake". Keep it to
        65 characters where you can and 72 at most, as GitHub adds the PR
        number when it merges.

        ## Why

        Start with what's wrong or missing without this change, in the
        present tense. Give the cause when it isn't obvious, and the reason
        for the approach when there was a real choice. Then say what the
        commit does about it. Name the repo's parts without introducing
        them, because the reader already knows them. A small fix needs a
        sentence, and a design change can take a short paragraph.

        The reason comes from my intent or the branch description when
        there is one (`git config branch.<name>.description`). A branch
        description covers the whole branch, so use it only for a commit it
        explains. Use my words where they fit. If neither is given and the
        diff doesn't make the reason plain, describe the problem the diff
        fixes and leave it there, because a guessed motive is worse than
        none.

        ## What

        Only for what the Why doesn't cover, such as side fixes or
        behaviour a reviewer would want to know about. Leave out changes
        they wouldn't miss. Write each bullet as a command, like the fix in
        the Why ("Treat a failed hyprctl query as on"), saying what behaves
        differently, not which file changed, as git already lists the
        files. Most small commits don't need a What.

        ## Notes

        Only a step I have to take before or after switching. Most commits
        don't have one.

        ## Names and links

        Call things by the names the code uses for them, and describe only
        what the diff changes.

        Write earlier changes and upstream ones in words ("the earlier
        HYPRLAND_NO_RT workaround", "nixpkgs PR 586820"). GitHub turns
        #123, owner/repo#123, GH-123 and github.com links to PRs, issues
        or commits into cross-references on the target, which is noise
        there. The (#123) GitHub appends to a squash-merged subject is
        fine, as GitHub adds it.

        ## Examples

        Four of my commits, of different kinds and sizes. Match their
        voice and length, not their wording.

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
        feat(claude-code): give commit-msg its own Claude token

        Why:
        The commit-msg zsh function runs claude -p on my interactive login,
        the token for which I have to renew by hand when it lapses. Now the
        function is given its own token from sops, with a year validity,
        leaving interactive sessions on their own login/token.

        What:
        - Add the token's expiry date to the weekly credential expiry check
        </example>
        </examples>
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
