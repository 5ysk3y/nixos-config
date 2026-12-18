{
  pkgs,
  nvd-summary,
  rebuild,
}:
let
  inherit
    (rebuild {
      inherit pkgs;
      why = "NixOS System Building";
    })
    tool
    inhibit
    ;
in
pkgs.writeShellApplication {
  name = "nix-build-system";
  runtimeInputs = [ nvd-summary ];
  text = ''
    CONFIG="''${NIXOS_CONFIG:-$HOME/nixos-config}"
    OUTFILE="$HOME/changes_$(date +%d-%m-%y).out"
    cd "$CONFIG"
    echo "Beginning build. This may take some time."
    echo ""
    ${inhibit} ${tool} build --flake "$CONFIG" --option eval-cache false --show-trace
    echo ""
    echo "Build complete. Providing result:"
    echo ""
    rm -rf ~/changes_*
    nvd-summary /run/current-system "$CONFIG"/result > "$OUTFILE"
    rm "$CONFIG"/result
    cat "$OUTFILE"
    echo "Result has been stored in $OUTFILE. Finished"
  '';
}
