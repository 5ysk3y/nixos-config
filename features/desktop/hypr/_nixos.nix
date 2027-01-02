{ config, ... }:
{
  imports = [ ./_quit-apps.nix ];

  programs = {
    hyprland.enable = true;
    # GTK settings, which Home Manager writes to dconf
    dconf.enable = true;
  };

  services.displayManager.defaultSession = "hyprland";

  # hypridle suspends with suspend-then-hibernate from 08:00 to midnight
  # (./_hypridle.nix). A suspend in those hours should stay in RAM until
  # midnight, so any return during the day wakes in a second. Overnight the
  # PC hibernates, with the RAM powered off. systemd only takes a fixed
  # HibernateDelaySec. So before each sleep, this service writes a runtime
  # setting with the time left until midnight, which systemd-sleep reads
  # when the sleep starts. A suspend-then-hibernate started overnight by
  # hand hibernates after a minute. The 2h here is only the fallback if the
  # service fails.
  systemd.sleep.settings.Sleep.HibernateDelaySec = "2h";
  systemd.services.hibernate-at-midnight = {
    description = "Hibernate a suspend at midnight";
    wantedBy = [ "sleep.target" ];
    before = [ "sleep.target" ];
    serviceConfig.Type = "oneshot";
    script = ''
      now=$(date +%s)
      if [ "$(date +%-H)" -lt 8 ]; then
        delay=60
      else
        delay=$(( $(date -d 'tomorrow 00:00' +%s) - now ))
      fi
      mkdir -p /run/systemd/sleep.conf.d
      printf '[Sleep]\nHibernateDelaySec=%ss\n' "$delay" \
        > /run/systemd/sleep.conf.d/50-hibernate-at-midnight.conf
    '';
  };

  # No X server: Hyprland and the SDDM greeter (kwin) are Wayland, and X11
  # apps run under XWayland. services.libinput defaults to
  # services.xserver.enable, and it's what installs libinput's udev rules
  # (device groups, quirks) that Hyprland's libinput reads, so it's kept on.
  services.libinput.enable = true;

  security = {
    # hyprlock runs one PAM conversation at a time and starts the next only
    # after a password is submitted. With pam_u2f in that stack, the touch
    # wait ran out a minute after locking (or broke when the YubiKey dropped
    # off USB for sleep), and the conversation sat at the password prompt
    # until a wrong password restarted it. So hyprlock's own stack is
    # password only, and the hyprlock wrapper (./_hyprlock.nix) keeps
    # retrying the YubiKey against hyprlock-u2f the whole time it's locked.
    pam.services = {
      hyprlock.u2fAuth = false;
      hyprlock-u2f = {
        u2fAuth = config.security.pam.u2f.enable;
        unixAuth = false;
      };
    };
    # hyprshutdown --vt runs `sudo -n chvt` once the session has closed
    sudo.extraRules = [
      {
        users = [ config.infra.host.username ];
        commands = [
          {
            command = "/run/current-system/sw/bin/chvt";
            options = [ "NOPASSWD" ];
          }
        ];
      }
    ];
  };
}
