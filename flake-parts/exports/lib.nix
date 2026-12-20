# Values several modules and packages share, as inputs.self.lib.<name>
_: {
  flake.lib = {
    # The targets systemd reaches once each kind of sleep has woken up. A
    # unit wanted by and ordered after them runs on every resume.
    sleepTargets = [
      "suspend.target"
      "hibernate.target"
      "hybrid-sleep.target"
      "suspend-then-hibernate.target"
    ];

    # This platform's rebuild tool, and the command that keeps the machine
    # awake while it runs, so it can't sleep part-way through a build or an
    # activation. Shared by the rebuild zsh function and nix-build-system.
    rebuild =
      { pkgs, why }:
      if pkgs.stdenv.hostPlatform.isDarwin then
        {
          tool = "darwin-rebuild";
          # Blocks idle sleep, and system sleep while on mains power
          inhibit = "caffeinate -is";
        }
      else
        {
          tool = "nixos-rebuild";
          # Sleep and shutdown only: an idle lock would pause hypridle and
          # keep the displays on for the whole build. Idle sleep still
          # waits, as keep-awake counts blocking sleep locks.
          inhibit = "systemd-inhibit --no-pager --no-legend --mode=block --what=sleep:shutdown --who=\"\${USER:-$(id -un)}\" --why='${why}'";
        };
  };
}
