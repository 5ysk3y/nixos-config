# Shuts the host down when the UPS runs low. The UPS is plugged into nexus
# (TrueNAS), whose NUT server tells its clients when to shut down.
#
# The password is a plain root:root 0600 file outside the Nix store,
# delivered by the host's bootstrap/servers/<host>.sh (via deploy.sh). The
# router and nexus also have to allow the host to reach port 3493.
_: {
  power.ups = {
    enable = true;
    mode = "netclient";
    upsmon.monitor.nexus = {
      # By address, so it doesn't depend on DNS during a power cut
      system = "apcups@192.168.10.200:3493";
      user = "upsmon";
      passwordFile = "/var/lib/ups-client-secrets/password";
      # nexus is the primary: it waits for the others, then shuts down last
      type = "secondary";
    };
  };
}
