# Values several NixOS modules share, as inputs.self.lib.<name>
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
  };
}
