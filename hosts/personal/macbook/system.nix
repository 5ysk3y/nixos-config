{ inputs }:
{ lib, pkgs, ... }:
{
  imports = [
    (lib.modules.importApply ./backup.nix { inherit inputs; })
    inputs.self.modules.darwin.linux-builder
    inputs.self.modules.darwin.wireshark
  ];

  # For bootstrap/deploy.sh, which deploys the servers from here
  environment.systemPackages = with pkgs; [
    nixos-rebuild
  ];

  # The name shown in Finder, AirDrop and Bluetooth. The network names
  # come from the hostname.
  networking.computerName = "MacBook Air";

  # On battery, low power mode and a short display sleep. power.sleep sets
  # battery and mains alike, so pmset sets each one itself.
  system.activationScripts.postActivation.text = lib.mkAfter ''
    /usr/bin/pmset -b lowpowermode 1 displaysleep 2
    /usr/bin/pmset -c displaysleep 30
  '';

  system.stateVersion = 5;
}
