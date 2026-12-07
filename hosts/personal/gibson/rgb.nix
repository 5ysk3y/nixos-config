# The RGB lighting, driven by the OpenRGB server.
#
# The server sets every device to the desk colour, and openrgb-breathe
# then breathes the case in that colour while the mouse stays static.
# Before a sleep the lighting goes dark, and after waking the server
# restarts and sets it again.
{ inputs }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (inputs.self.lib) sleepTargets;

  # The desk lighting colour, which the case breathes in (openrgb-breathe)
  rgbColour = "0000FF";
  openrgbPort = config.services.hardware.openrgb.server.port;

  # Runs the scripts that talk to the OpenRGB server
  openrgbPython = "${pkgs.python3.withPackages (ps: [ ps.openrgb-python ])}/bin/python -I";

  # What those scripts need to reach the server on localhost, and no more
  openrgbClientSandbox = {
    DynamicUser = true;
    PrivateDevices = true;
    ProtectHome = true;
    RestrictAddressFamilies = [
      "AF_INET"
      "AF_INET6"
    ];
  };
in
{
  services.hardware.openrgb = {
    enable = true;
    motherboard = "amd";
  };

  systemd.services = {
    # The RAM stays powered while suspended, and so do the RGB controllers
    # on its sticks, which keep showing their last colour. Setting them
    # black first keeps the case dark. openrgb-breathe stops first (it
    # conflicts with sleep.target) so it can't light them again. The script
    # waits until the server has written black to the hardware, which the
    # openrgb command doesn't, so the sleep can't freeze a stick still lit.
    # rgb-restore-after-sleep sets the desk lighting again on wake. The
    # motherboard is left breathing on its own instead, so the fans' own
    # rainbow doesn't show on wake while the server is finding it (off.py
    # says why). Its "Breathing" in the desk colour is also saved on the
    # board as its power-on effect, a one-off done by hand outside Nix.
    rgb-off-before-sleep = {
      description = "Turn the RGB lighting off before sleep";
      wantedBy = [ "sleep.target" ];
      before = [ "sleep.target" ];
      after = [
        "openrgb.service"
        "openrgb-breathe.service"
      ];
      environment = {
        OFF_KEEP_DEVICE = "ASUS ROG STRIX";
        OFF_KEEP_MODE = "Breathing";
        OFF_KEEP_COLOUR = rgbColour;
        OPENRGB_PORT = toString openrgbPort;
      };
      serviceConfig = openrgbClientSandbox // {
        Type = "oneshot";
        ExecStart = "${openrgbPython} ${./applications/openrgb/off.py}";
        # Never hold up the sleep for long
        TimeoutStartSec = 20;
      };
    };

    # Given colour options, the server sets every device to the desk colour
    # once it has found them, then keeps serving. openrgb-breathe takes over
    # the case from there. The mouse keeps this static colour.
    openrgb.serviceConfig.ExecStart = lib.mkForce (
      lib.escapeShellArgs [
        (lib.getExe config.services.hardware.openrgb.package)
        "--server"
        "--server-port"
        openrgbPort
        "-c"
        rgbColour
        "-m"
        "Direct"
      ]
    );

    # The OpenRGB server finds its devices only when it starts. A hibernate
    # restores it as it was, but the RAM sticks and USB devices have lost
    # power and come back reset, so its view of them is stale. Restarting
    # it after every sleep finds them again as they are now and sets the
    # desk lighting on them.
    rgb-restore-after-sleep = {
      description = "Restart OpenRGB to restore the RGB lighting after sleep";
      wantedBy = sleepTargets;
      after = sleepTargets;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.systemd}/bin/systemctl restart openrgb.service";
      };
    };

    # Breathes the case lighting in step through the OpenRGB server. The
    # controllers' own breathing modes run at their own speeds and the RAM
    # has none, so one clock drives them all instead. It starts and
    # restarts with the server, so rgb-restore-after-sleep brings it back
    # on wake. The mouse stays static, since a wireless mouse would spend
    # battery taking 25 updates a second.
    openrgb-breathe = {
      description = "Breathe the RGB lighting in step";
      wantedBy = [ "openrgb.service" ];
      partOf = [ "openrgb.service" ];
      after = [ "openrgb.service" ];
      conflicts = [ "sleep.target" ];
      before = [ "sleep.target" ];
      environment = {
        BREATHE_COLOUR = rgbColour;
        BREATHE_PERIOD = "8";
        BREATHE_EXCLUDE = "Aerox";
        OPENRGB_PORT = toString openrgbPort;
      };
      serviceConfig = openrgbClientSandbox // {
        ExecStart = "${openrgbPython} ${./applications/openrgb/breathe.py}";
        # Until the server is listening, and whenever it goes away
        Restart = "always";
        RestartSec = 3;
      };
    };
  };
}
