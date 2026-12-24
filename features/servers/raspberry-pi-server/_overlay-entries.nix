# Audit metadata for the temporary workarounds in ./_module.nix. None of them
# are overlays, so every entry is tracking-only. See
# hosts/personal/gibson/overlays/overlay-entries.nix for the convention.
# The _ prefix keeps import-tree from loading it as a flake-parts module.
_: {
  tracked = [
    {
      id = "macb-offloads";
      meta = {
        # The issue can close before the fix reaches nixpkgs' kernel. Once a
        # stable release has the fix, switch to nixpkgs-version, with
        # attr = "linux_<series>.version" and that release as the threshold.
        strategy = "nixpkgs-issue";
        trackingOnly = true;
        description = "Turns off the Pi 5 Ethernet's TSO, GSO and scatter-gather, which make it stop sending for seconds at a time";
        systems = [ "aarch64-linux" ];
        trackingIssues = [
          {
            repo = "raspberrypi/linux";
            number = 7661;
          }
        ];
        notes = "Before removing, check that the locked kernel's macb driver has 'net: macb: restart the transmitter from every TX poll': its macb_main.c no longer mentions txubr_pending. Then delete systemd.network.links.\"10-macb-offloads\" from features/servers/raspberry-pi-server/_module.nix with this entry.";
      };
    }
  ];
}
