_: {
  flake.modules.homeManager.qutebrowser = ./_module.nix;

  # qute-rbw's rules for which logins it may fill, checked by nix flake check
  perSystem =
    { lib, pkgs, ... }:
    let
      quteRbw = import ./_qute-rbw {
        inherit lib pkgs;
        inherit (pkgs) rbw;
      };
      python = pkgs.python3.withPackages (ps: [ ps.publicsuffixlist ]);
    in
    {
      checks.qute-rbw =
        pkgs.runCommand "qute-rbw-tests"
          {
            QUTE_RBW = lib.getExe quteRbw;
          }
          ''
            ${lib.getExe python} ${./_qute-rbw/test_qute_rbw.py} -v
            touch $out
          '';
    };
}
