# SteelSeries Aerox 5 mice: lets rivalcfg reach them without root, for
# Waybar's custom/steelseries battery and colour scripts
# (features/desktop/waybar/_scripts) and from the command line.
#
# uaccess gives the user at the seat access, and nobody else. systemd only
# acts on the tag in 73-seat-late.rules, so the rules go in their own 70-
# file: services.udev.extraRules lands in 99-local.rules, too late for it.
{ lib, pkgs, ... }:
let
  # Aerox 5, Aerox 5 Wireless (wired mode), Aerox 5 Wireless (2.4 GHz)
  productIds = [
    "1850"
    "1854"
    "1852"
  ];

  rule =
    subsystem: id:
    ''SUBSYSTEM=="${subsystem}", ATTRS{idVendor}=="1038", ATTRS{idProduct}=="${id}", TAG+="uaccess"'';
in
{
  environment.systemPackages = [ pkgs.rivalcfg ];

  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/70-steelseries-aerox.rules" (
      lib.concatLines (
        lib.concatMap (id: [
          (rule "hidraw" id)
          (rule "usb" id)
        ]) productIds
      )
    ))
  ];
}
