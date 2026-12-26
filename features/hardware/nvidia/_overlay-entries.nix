# Audit metadata for the temporary driver patch in ./_module.nix. It's set
# there rather than in an overlay, so the entry is tracking-only. See
# hosts/personal/gibson/overlays/overlay-entries.nix for the convention.
# The _ prefix keeps import-tree from loading it as a flake-parts module.
_: {
  tracked = [
    {
      id = "nvidia-open-dma-mapping";
      meta = {
        # NVIDIA rarely merges pull requests on GitHub, so this follows the
        # nixpkgs issue rather than open-gpu-kernel-modules PR 1542.
        strategy = "nixpkgs-issue";
        trackingOnly = true;
        description = "Stops the open NVIDIA module crashing or locking up the desktop after a failed DMA mapping";
        systems = [ "x86_64-linux" ];
        trackingIssues = [
          {
            repo = "NixOS/nixpkgs";
            number = 602703;
          }
        ];
        notes = "Before removing, check that the locked driver has the fix: on a failed insert, intermapRegisterDmaMapping in src/nvidia/src/kernel/rmapi/mapping_list.c no longer unlinks devMemoryTableNode unless that call added it. If the patch stops applying after a driver update, check the same place. Then set hardware.nvidia.package in features/hardware/nvidia/_module.nix back to the plain production driver with this entry.";
      };
    }
  ];
}
