# A recursive DNS resolver for AdGuard on the router, which asks each
# resolver it has in parallel and uses the first answer. It looks names up
# from the root servers itself, with DNSSEC, and forwards nothing.
#
# It knows nothing about home.arpa: AdGuard answers those names. So the
# host keeps using AdGuard for its own lookups (resolveLocalQueries below),
# or it couldn't find the CA.
{ config, lib, ... }:
let
  cfg = config.features.servers.unboundResolver;
  # The router's address on the service VLAN, where AdGuard's queries come from
  router = "192.168.20.1";
in
{
  options.features.servers.unboundResolver.threads = lib.mkOption {
    type = lib.types.ints.positive;
    default = 1;
    example = 4;
    description = "Threads for unbound: the number of cores the host has.";
  };

  config = {
    services.unbound = {
      enable = true;
      resolveLocalQueries = false;
      # On by default only where remote-control isn't used, and the module
      # always sets that
      checkconf = true;
      # For unbound-control, such as its stats
      localControlSocketPath = "/run/unbound/unbound.ctl";

      settings.server = {
        # Not 0.0.0.0, as systemd-resolved has port 53 on 127.0.0.53
        interface = [
          "127.0.0.1"
          config.features.servers.base.address
        ];
        access-control = [
          "0.0.0.0/0 refuse"
          "127.0.0.1/32 allow"
          "${router}/32 allow"
        ];
        # No IPv6 route to the internet
        do-ip6 = false;

        num-threads = cfg.threads;
        # A power of two near the thread count, so threads rarely wait for
        # each other's part of the cache
        msg-cache-slabs = 4;
        rrset-cache-slabs = 4;
        infra-cache-slabs = 4;
        key-cache-slabs = 4;
        # Limits, not reservations, but unbound can use about twice these
        # once full, and the smallest host has 1 GB of memory. A home
        # network's lookups don't come close to filling them.
        msg-cache-size = "64m";
        rrset-cache-size = "128m";

        # Keep names for at least 20 minutes, even if they ask for less
        cache-min-ttl = 1200;
        # Refresh popular names before they expire, and answer from an
        # expired entry for up to an hour while looking it up again
        prefetch = true;
        prefetch-key = true;
        serve-expired = true;
        serve-expired-ttl = 3600;
        serve-expired-reply-ttl = 30;

        # Remember how each upstream server performs for 2 hours, and keep
        # retrying the ones that were down
        infra-host-ttl = 7200;
        infra-keep-probing = true;

        hide-identity = true;
        hide-version = true;
        harden-glue = true;
        harden-dnssec-stripped = true;
        # Answer for names DNSSEC has already proved don't exist
        aggressive-nsec = true;
        # Avoids fragmented replies
        edns-buffer-size = 1232;

        # Public names may not resolve to private addresses (DNS rebinding)
        private-address = [
          "10.0.0.0/8"
          "172.16.0.0/12"
          "192.168.0.0/16"
          "169.254.0.0/16"
          "fd00::/8"
          "fe80::/10"
        ];
      };
    };

    features.system = {
      firewallAllowlist."53" = [ router ];
      firewallAllowlistUDP."53" = [ router ];
    };
  };
}
