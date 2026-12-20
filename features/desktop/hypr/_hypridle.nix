{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Turn the displays back on only once Hyprland has the seat again. After
  # hibernate, logind hands the DRM device back to Hyprland a moment after
  # PrepareForSleep(false). A DPMS commit (or a wtype keypress, which
  # key_press_enables_dpms turns into one) made before then fails with
  # "drm: Session inactive". aquamarine's restore after the seat returns then
  # fails with EINVAL on the outputs DPMS had disabled, and the screens stay
  # black until Hyprland restarts.
  #
  # alwaysSettle: after sleep, logind marks the session active before libseat
  # has processed the ResumeDevice signal, so the session can already look
  # active while aquamarine is still taking the device back. Without it (a
  # plain idle wake), the settle delay only applies if the session wasn't
  # active to begin with.
  waitForSeat =
    { alwaysSettle }:
    ''
      sid=$(${pkgs.systemd}/bin/loginctl show-user "$(id -un)" -p Display --value)
      settle=${if alwaysSettle then "1" else "0"}
      for _ in $(seq 1 60); do
        [ "$(${pkgs.systemd}/bin/loginctl show-session "$sid" -p Active --value)" = yes ] && break
        settle=1
        sleep 0.5
      done
      # Leave aquamarine time to take the device back
      if [ "$settle" = 1 ]; then
        sleep 2
      fi
    '';
  cfg = config.features.home.hyprland;

  # The NVIDIA driver doesn't resend an output's HDR metadata after DPMS:
  # Hyprland and aquamarine recommit the same metadata, the driver sees
  # nothing new, and the monitor gets a BT.2020 signal without PQ metadata
  # (on the BenQ EX2780Q, "HDR emulation"). Switching the output to SDR and
  # back changes the metadata, so the driver sends it again. hl.monitor only
  # updates the fields given on the existing rule.
  setCm = output: cm: lib.escapeShellArg ''hl.monitor({ output = "${output}", cm = "${cm}" })'';
  reassertHdr = lib.optionalString (cfg.hdrOutputs != [ ]) (
    ''
      sleep 1
    ''
    + lib.concatMapStrings (output: ''
      hyprctl eval ${setCm output "srgb"}
      sleep 1
      hyprctl eval ${setCm output "hdr"}
    '') cfg.hdrOutputs
  );

  dpmsOn = ''
    hyprctl dispatch 'hl.dsp.dpms({ action = "enable" })'
  ''
  + reassertHdr
  + ''
    ${pkgs.wtype}/bin/wtype -k escape
  '';

  # After a sleep that hypridle itself started (the 1800s listener), both
  # after_sleep_cmd and the 420s listener's on-resume fire. They share this
  # lock so the listener's DPMS enable can't land in the middle of the
  # resume script's reload: the resume script waits for the lock, and the
  # listener skips its run while the resume script holds it, since that
  # script turns the displays on itself.
  lock = ''
    exec 9>"''${XDG_RUNTIME_DIR:-/tmp}/hypr-resume.lock"
  '';
  flock = "${pkgs.util-linux}/bin/flock";

  dpmsOnWhenActive = pkgs.writeShellScript "hypr-dpms-on-when-active" (
    lock
    + ''
      ${flock} -n 9 || exit 0
    ''
    + waitForSeat { alwaysSettle = false; }
    + dpmsOn
  );

  # After sleep only. When the outputs were still on at suspend, the NVIDIA
  # driver can reject aquamarine's restore with EINVAL as well
  # (hyprwm/aquamarine#387, #433), and nothing retries it. DPMS enable is then
  # a no-op because Hyprland thinks the outputs are on. A reload makes Hyprland
  # re-apply every monitor rule, which modesets the outputs from scratch
  # (hyprwm/Hyprland discussion #17002). It does not re-run hyprland.start.
  resumeAfterSleep = pkgs.writeShellScript "hypr-resume-after-sleep" (
    lock
    + ''
      ${flock} 9
    ''
    + waitForSeat { alwaysSettle = true; }
    + ''
      hyprctl reload
      sleep 1
    ''
    + dpmsOn
  );

  # Idle sleep. From 08:00 to midnight, when the PC may be used again soon,
  # suspend first and hibernate at midnight (./_nixos.nix).
  # Overnight, hibernate straight away, since it draws less power than
  # suspend and nobody is likely to wake it before morning.
  idleSleep = pkgs.writeShellScript "hypr-idle-sleep" ''
    hour=$(${pkgs.coreutils}/bin/date +%-H)
    if [ "$hour" -ge 8 ]; then
      exec ${pkgs.systemd}/bin/systemctl suspend-then-hibernate
    fi
    exec ${pkgs.systemd}/bin/systemctl hibernate
  '';

  # A listener fires once per idle spell, so the sleep listener starts this
  # rather than sleeping outright. It waits while keep-awake reports
  # anything holding off sleep (./_keep-awake.nix), and sleeps once nothing
  # does, so music that stops an hour into an idle spell still lets the PC
  # sleep. The listener's on-resume stops it on any input.
  keepAwake = lib.getExe config.features.home.hyprland.keepAwake.package;
  idleSleepWhenFree = pkgs.writeShellScript "hypr-idle-sleep-when-free" ''
    last=
    while reasons=$(${keepAwake} blockers); do
      if [ "$reasons" != "$last" ]; then
        echo "Holding off idle sleep: ''${reasons//$'\n'/, }"
        last=$reasons
      fi
      sleep 60
    done
    echo "Nothing holds off idle sleep"
    exec ${idleSleep}
  '';
in
{
  options.features.home.hyprland = {
    hdrOutputs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "desc:BNQ BenQ EX2780Q 66L07726019" ];
      description = ''
        Outputs (as in their hl.monitor rule's `output`) running cm = "hdr"
        whose HDR metadata is resent after the displays turn back on, by
        switching them to SDR and back. Each one blanks for about a second.
      '';
    };
  };

  config = {
    home.packages = with pkgs; [ wtype ];

    systemd.user.services.idle-sleep = {
      Unit.Description = "Idle sleep once nothing holds it off";
      Service = {
        Type = "exec";
        ExecStart = "${idleSleepWhenFree}";
      };
    };
    services = {
      hypridle = {
        enable = true;
        settings = {
          general = {
            lock_cmd = "pidof hyprlock || hyprlock";
            after_sleep_cmd = "${resumeAfterSleep}";
            # Also lock when something else starts the sleep. hypridle holds
            # off the sleep until the screen is locked.
            before_sleep_cmd = "loginctl lock-session";
            on_unlock_cmd = "wtype -k escape";
          };

          listener = [
            {
              timeout = 300;
              on-timeout = "dimland -a 0.5";
              on-resume = "dimland stop";
            }
            {
              timeout = 360;
              on-timeout = "loginctl lock-session";
            }
            {
              timeout = 420;
              on-timeout = "sleep 1 && hyprctl dispatch 'hl.dsp.dpms({ action = \"disable\" })'";
              on-resume = "${dpmsOnWhenActive}";
            }
            {
              timeout = 1800;
              on-timeout = "systemctl --user start --no-block idle-sleep.service";
              on-resume = "systemctl --user stop --no-block idle-sleep.service";
            }
          ];
        };
      };
    };
  };
}
