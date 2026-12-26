{
  config,
  pkgs,
  ...
}:
let
  inherit (config.boot.kernelPackages.nvidiaPackages) production;

  # When GPU memory runs short, mapping a block of it can fail. The 620
  # driver then removes a record it still needs, and later crashes the
  # kernel or locks up every program using the GPU.
  dmaMappingFix = pkgs.fetchpatch {
    name = "nvidia-open-dma-mapping-cleanup.patch";
    url = "https://github.com/NVIDIA/open-gpu-kernel-modules/commit/4e49e2a954817b8a76e1a9cc866f260ea0f93351.patch";
    hash = "sha256-5HeFfKCfeKMgEkTRVLTlBgV8tRmqcCgykJDeeyIU3xg=";
  };
in
{
  # Loaded here because the NVIDIA module only adds nvidia, nvidia_modeset
  # and nvidia_drm to boot.kernelModules while services.xserver.enable is on,
  # and there's no X server (features/desktop/hypr). nvidia_drm is what gives
  # Hyprland its DRM device.
  boot.kernelModules = [
    "nvidia"
    "nvidia_modeset"
    "nvidia_uvm"
    "nvidia_drm"
  ];

  # How the NVIDIA module is switched on, X server or not
  services.xserver.videoDrivers = [ "nvidia" ];

  environment.sessionVariables = {
    GBM_BACKEND = "nvidia-drm";
    LIBVA_DRIVER_NAME = "nvidia";
    NVD_BACKEND = "direct";
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
    __GL_MaxFramesAllowed = "1";
    # VRR is left to each host's Hyprland monitor rules (gibson: vrr = 2,
    # fullscreen only); __GL_VRR_ALLOWED=0 here would opt every GL app out
  };

  hardware = {
    nvidia = {
      modesetting.enable = true;
      open = true;
      powerManagement.enable = true;
      nvidiaSettings = true;
      # Only the kernel module is patched, so the rest of the driver still
      # comes from the cache. Temporary: see ./_overlay-entries.nix.
      package = production // {
        open = production.open.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [ dmaMappingFix ];
        });
      };
    };
    graphics.extraPackages = with pkgs; [ nvidia-vaapi-driver ];
  };
}
