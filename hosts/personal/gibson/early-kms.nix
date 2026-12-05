# Early KMS for Plymouth, without breaking hibernate resume.
#
# Loading the NVIDIA driver in the initrd lets the video= kernel
# parameters (hardware-configuration.nix) choose which monitors Plymouth
# and the LUKS prompt show on. Without it, Plymouth draws on the
# firmware's framebuffer, on whichever monitors the UEFI lit up.
#
# The catch is resuming from hibernation. The initrd kernel has to put
# its devices to sleep before it hands over to the saved image, and the
# NVIDIA driver refuses ("nv_pmops_freeze returns -5"), so the kernel
# drops the image and boots fresh. The driver's PM notifier doesn't
# handle PM_RESTORE_PREPARE (NVIDIA open-gpu-kernel-modules issue 1343,
# still unhandled in 620.85.02).
#
# nvidia-resume-unload works around that. Just before the resume, it
# reads the swap header, and only when a hibernation image is waiting
# does it quit Plymouth and unload the driver, so there's no NVIDIA
# device left to refuse. The restored system brings its own driver
# state back. Normal boots are untouched. If the image fails to restore
# for another reason, the boot carries on and stage 2 loads the driver
# from boot.kernelModules (features/hardware/nvidia).
#
# Every step is logged to the kernel log, prefixed with
# nvidia-resume-unload. A successful restore discards the initrd's log
# along with the rest of the boot kernel, so those lines only show up in
# the journal of a boot where the restore failed.
{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  resumeDevice = config.boot.resumeDevice;
  resumeDeviceUnit = "${utils.escapeSystemdPath resumeDevice}.device";

  # The outputs a video=<output>:d kernel parameter turns off
  # (hardware-configuration.nix)
  forcedOff = lib.concatMap (
    p:
    let
      output = builtins.match "video=([^:]+):d" p;
    in
    if output == null then [ ] else output
  ) config.boot.kernelParams;
in
{
  boot.initrd.kernelModules = [
    "nvidia"
    "nvidia_modeset"
    "nvidia_drm"
  ];

  # The video=<output>:d parameters turn the side monitors off, so Plymouth
  # and the LUKS prompt show on the main monitor only. Once Plymouth has
  # quit, this has the kernel detect them again before the display manager
  # starts.
  systemd.services.reenable-monitors = {
    description = "Re-enable DRM outputs forced off for Plymouth boot splash";
    after = [ "plymouth-quit.service" ];
    before = [ "display-manager.service" ];
    wantedBy = [ "graphical.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "reenable-side-monitors" ''
        for conn in ${lib.escapeShellArgs forcedOff}; do
          for f in /sys/class/drm/card*-"$conn"/status; do
            if [ -e "$f" ]; then
              echo detect > "$f"
            fi
          done
        done
      '';
    };
  };

  boot.initrd.systemd.services.nvidia-resume-unload = {
    description = "Unload the NVIDIA driver before resuming from hibernation";
    wantedBy = [ "systemd-hibernate-resume.service" ];
    before = [ "systemd-hibernate-resume.service" ];
    requires = [ resumeDeviceUnit ];
    after = [
      resumeDeviceUnit
      "systemd-modules-load.service"
      "plymouth-start.service"
    ];
    # systemd-hibernate-resume runs before local-fs-pre.target, so the
    # default dependencies on basic.target would make an ordering cycle
    unitConfig = {
      DefaultDependencies = false;
      ConditionKernelCommandLine = "!noresume";
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      log() { echo "<6>nvidia-resume-unload: $*" > /dev/kmsg; }

      if [ ! -d /sys/module/nvidia ]; then
        log "nvidia not loaded in the initrd, nothing to do"
        exit 0
      fi

      # The last 10 bytes of the swap header's first page read SWAPSPACE2
      # normally and S1SUSPEND while a hibernation image is waiting
      sig=$(dd if=${resumeDevice} bs=4096 count=1 status=none | tail -c 10 | head -c 9)
      case "$sig" in
        S1SUSPEND) ;;
        *)
          log "swap header reads '$sig', no image, normal boot"
          exit 0
          ;;
      esac
      log "hibernation image found on ${resumeDevice}, unloading the NVIDIA driver"

      # Plymouth holds the DRM device open, which keeps nvidia_drm in use
      if plymouth --ping; then
        plymouth --wait quit
        log "plymouth quit (exit $?)"
      fi

      for m in nvidia_uvm nvidia_drm nvidia_modeset nvidia; do
        [ -d "/sys/module/$m" ] || continue
        tries=0
        until rmmod "$m" 2>/dev/null; do
          tries=$((tries + 1))
          # fbcon bound to the nvidia-drm framebuffer also keeps it in use
          if [ "$tries" -eq 5 ] && [ "$m" = nvidia_drm ]; then
            for c in /sys/class/vtconsole/vtcon*; do
              grep -q 'frame buffer' "$c/name" && echo 0 > "$c/bind" \
                && log "unbound fbcon ($c)"
            done
          fi
          if [ "$tries" -ge 25 ]; then
            log "FAILED to unload $m: refcnt=$(cat /sys/module/$m/refcnt) holders=[$(ls /sys/module/$m/holders | tr '\n' ' ')]"
            log "resume will probably fail and boot fresh"
            exit 0
          fi
          sleep 0.2
        done
        log "unloaded $m"
      done
      log "driver unloaded, handing over to resume"
    '';
  };
}
