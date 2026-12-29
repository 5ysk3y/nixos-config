# Audit metadata for the temporary workarounds in ./_module.nix. None of them
# are overlays, so every entry is tracking-only. See
# hosts/personal/gibson/overlays/overlay-entries.nix for the convention.
# The _ prefix keeps import-tree from loading it as a flake-parts module.
_: {
  tracked = [
    {
      id = "macb-tx-stalls";
      meta = {
        # The issue can close before the fix reaches nixpkgs' kernel. Once a
        # stable release has the fix, switch to nixpkgs-version, with
        # attr = "linux_<series>.version" and that release as the threshold.
        strategy = "nixpkgs-issue";
        trackingOnly = true;
        description = "Replaces the Pi 5's Ethernet driver with a patched copy, as the kernel's own stops sending for seconds at a time";
        systems = [ "aarch64-linux" ];
        trackingIssues = [
          {
            repo = "raspberrypi/linux";
            number = 7661;
          }
        ];
        notes = "If a kernel update stops the patch applying, the build of macb-rp1 fails: check whether the new kernel has some of the commits the patch lists, and redo it without them. Remove it once the locked kernel has them all; its macb_main.c then no longer mentions txubr_pending. Delete everything that mentions macb_rp1 or macb_driver_init from features/servers/raspberry-pi-server/_module.nix, with _macb-rp1.nix, macb-tx-stalls.patch and this entry.";
      };
    }
    {
      id = "macb-offloads";
      meta = {
        # As for macb-tx-stalls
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
        notes = "Can go before macb-tx-stalls, once webserver has run a few weeks on the patched driver with no 'transmit queue 0 timed out' in journalctl -k. Delete systemd.network.links.\"10-macb-offloads\" from features/servers/raspberry-pi-server/_module.nix with this entry.";
      };
    }
  ];
}
