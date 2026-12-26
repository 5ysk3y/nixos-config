# The reverse proxies behind haproxy on the router (192.168.1.254), which
# sends traffic to webServer and falls back to webstandby. Both proxies
# are built from this module, so they serve the same sites in the same
# way; each host sets only its peer's address.
#
# Listeners:
#   80, 443     plain, for clients that connect directly: theMonitor's web
#               checks and admin tests. haproxy uses these too until it
#               switches to the two below.
#   8080, 8443  PROXY protocol, for haproxy only. nginx takes the client's
#               real address from the header, so access logs, Vaultwarden
#               and Home Assistant see who's connecting, not the router.
#   8081        challenge tokens for the peer proxy (see certificates below)
#
# Certificates: each proxy orders its own from step-ca by HTTP-01. The CA's
# check goes through haproxy, which sends it to whichever proxy is up,
# webServer while it's up. So a proxy that doesn't have the token asks its
# peer for it, on 8081. That listener only serves local tokens and never
# asks back, so two proxies missing a token can't loop.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.features.servers.webProxy;

  # haproxy's address on the service VLAN, where it reaches the proxies from
  haproxy = "192.168.20.1";
  # theMonitor, for Zabbix's web and certificate checks
  monitor = "192.168.10.3";
  # gibson, the MacBook and the MacBook over the VPN, for direct tests
  adminHosts = [
    "192.168.1.100"
    "192.168.1.113"
    "10.6.0.4"
  ];

  acmeRoot = "/var/lib/acme/acme-challenge";

  # The home root, so the proxy can verify an upstream that serves its own
  # certificate (Vaultwarden on theVault)
  homeRootCa = pkgs.writeText "home-root-ca.crt" (lib.concatLines config.security.pki.certificates);

  # Headers for every site. Sites whose app sets its own framing and
  # content-type headers (Vaultwarden, Home Assistant) take only HSTS, so
  # responses don't carry the header twice.
  hsts = ''add_header Strict-Transport-Security "max-age=31536000" always;'';
  securityHeaders = ''
    ${hsts}
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-Frame-Options "SAMEORIGIN" always;
  '';

  # A site: HTTPS only (port 80 redirects, apart from ACME challenges), a
  # certificate of its own, and the peer as the fallback for tokens. Every
  # site must use this: it also turns on the recommended proxy headers for
  # each location. Setting them globally as well fails the build, as gixy
  # then rejects the fallback location nixpkgs writes, for dropping them.
  site =
    attrs:
    {
      forceSSL = true;
      enableACME = true;
      acmeFallbackHost = "${cfg.peer}:8081";
    }
    // attrs
    // {
      locations = lib.mapAttrs (_: location: { recommendedProxySettings = true; } // location) (
        attrs.locations or { }
      );
    };

  # Sonarr, Radarr and Prowlarr. SignalR uses a WebSocket, and searches and
  # API calls can take minutes.
  arr =
    port:
    site {
      extraConfig = securityHeaders;
      locations."/" = {
        proxyPass = "http://192.168.20.6:${toString port}";
        proxyWebsockets = true;
        extraConfig = ''
          proxy_read_timeout 600s;
          proxy_send_timeout 600s;
        '';
      };
    };
in
{
  options.features.servers.webProxy.peer = lib.mkOption {
    type = lib.types.str;
    example = "192.168.20.5";
    description = ''
      The other proxy's address. This proxy asks it for ACME challenge
      tokens it doesn't have, and lets it fetch tokens from here.
    '';
  };

  config = {
    services.nginx = {
      enable = true;

      # Mozilla's intermediate profile (TLS 1.2 and 1.3) for every site
      recommendedTlsSettings = true;
      recommendedOptimisation = true;
      recommendedGzipSettings = true;

      defaultListen = [
        {
          addr = "0.0.0.0";
          port = 80;
          ssl = false;
        }
        {
          addr = "0.0.0.0";
          port = 443;
          ssl = true;
        }
        {
          addr = "0.0.0.0";
          port = 8080;
          ssl = false;
          proxyProtocol = true;
        }
        {
          addr = "0.0.0.0";
          port = 8443;
          ssl = true;
          proxyProtocol = true;
        }
      ];

      commonHttpConfig = ''
        # Pass on an app's redirects as they are. Part of the recommended
        # proxy settings, but only when they're set globally.
        proxy_redirect off;

        # The client's address from haproxy's PROXY header. On 80 and 443,
        # which have no header, the connection's own address stays.
        set_real_ip_from ${haproxy};
        real_ip_header proxy_protocol;

        # Jellyfin clients put api_key= in URLs. Log every site with the
        # key's value replaced, so no app's key ends up in the access log.
        map $request $request_no_api_key {
          ~*^(?<prefix>.*[\?&]api_key=)[^&]*(?<suffix>.*)$  "''${prefix}***''${suffix}";
          default                                          $request;
        }
        log_format main_no_api_key '$remote_addr - $remote_user [$time_local] '
                                   '"$request_no_api_key" $status $body_bytes_sent '
                                   '"$http_referer" "$http_user_agent" $host';
        access_log /var/log/nginx/access.log main_no_api_key;
      '';

      virtualHosts = {
        # The default server, and what haproxy's health checks request:
        # /health on 80 and on 443 (SNI health.home.arpa). Anything else
        # that reaches it, such as a name no site serves, gets no answer.
        "health.home.arpa" = {
          default = true;
          addSSL = true;
          enableACME = true;
          acmeFallbackHost = "${cfg.peer}:8081";
          locations."= /health".extraConfig = ''
            access_log off;
            default_type text/plain;
            return 200 'ok';
          '';
          locations."/".return = "444";
        };

        "adguard.home.arpa" = site {
          extraConfig = ''
            ${securityHeaders}
            client_max_body_size 10m;
          '';
          locations."/".proxyPass = "http://192.168.1.1:8080";
        };

        # Nix uploads to the cache are large and slow
        "attic.home.arpa" = site {
          extraConfig = ''
            ${securityHeaders}
            client_max_body_size 1024m;
            client_body_timeout 3600s;
          '';
          locations."/" = {
            proxyPass = "http://192.168.20.110:8080";
            extraConfig = ''
              proxy_request_buffering off;
              proxy_buffering off;
              proxy_send_timeout 3600s;
              proxy_read_timeout 3600s;
            '';
          };
        };

        # Vaultwarden serves its own certificate from step-ca, checked here
        # against the home root
        "bitwarden.home.arpa" = site {
          extraConfig = ''
            ${hsts}
            client_max_body_size 525m;
          '';
          locations."/" = {
            proxyPass = "https://192.168.20.9:8000";
            proxyWebsockets = true;
            extraConfig = ''
              proxy_ssl_verify on;
              proxy_ssl_trusted_certificate ${homeRootCa};
              proxy_ssl_name thevault.home.arpa;
              proxy_ssl_server_name on;
            '';
          };
        };

        "home-assistant.home.arpa" = site {
          extraConfig = hsts;
          locations."/" = {
            proxyPass = "http://192.168.1.118:8123";
            proxyWebsockets = true;
          };
        };

        # Following Jellyfin's own nginx guide
        "jellyfin.home.arpa" = site {
          extraConfig = ''
            ${securityHeaders}
            client_max_body_size 20m;
            add_header Content-Security-Policy "default-src https: data: blob: http://image.tmdb.org; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline' https://www.gstatic.com/cv/js/sender/v1/cast_sender.js https://www.gstatic.com/eureka/clank/95/cast_sender.js https://www.gstatic.com/eureka/clank/96/cast_sender.js https://www.gstatic.com/eureka/clank/97/cast_sender.js https://www.youtube.com blob:; worker-src 'self' blob:; connect-src 'self'; object-src 'none'; frame-ancestors 'self'" always;
          '';
          locations = {
            "= /".return = "302 https://$host/web/";
            # So /web/#!/ works, not only /web/index.html#!/
            "= /web/".proxyPass = "http://192.168.20.6:8096/web/index.html";
            "/" = {
              proxyPass = "http://192.168.20.6:8096";
              # Streams start sooner without nginx buffering them
              extraConfig = "proxy_buffering off;";
            };
            "/socket" = {
              proxyPass = "http://192.168.20.6:8096";
              proxyWebsockets = true;
            };
          };
        };

        "prowlarr.home.arpa" = arr 9696;
        "radarr.home.arpa" = arr 7878;
        "sonarr.home.arpa" = arr 8989;

        # Challenge tokens for the peer proxy only. No fallback here, which
        # is what stops two proxies asking each other in a loop.
        "acme-peer" = {
          serverName = "_";
          listen = [
            {
              addr = "0.0.0.0";
              port = 8081;
            }
          ];
          locations."^~ /.well-known/acme-challenge/".root = acmeRoot;
          locations."/".return = "404";
        };
      };
    };

    # 60-day certificates from the home CA, renewed with 30 days left. The
    # ACME module makes a self-signed placeholder first, so nginx starts on
    # a new host before the real ones arrive. haproxy's health check
    # rejects the placeholder, so it sends this proxy no traffic until then.
    security.acme = {
      acceptTerms = true;
      defaults = {
        server = "https://ca.home.arpa/acme/acme/directory";
        keyType = "ec256";
      };
      # Set on each certificate, as nixpkgs doesn't pass this one on from
      # defaults: without it, renewal waits until 20 days are left, which is
      # when Zabbix starts to warn
      certs = lib.mapAttrs (_: _: { validMinDays = 30; }) (
        lib.filterAttrs (_: host: host.enableACME) config.services.nginx.virtualHosts
      );
    };

    features.system.firewallAllowlist = {
      "80" = [
        haproxy
        monitor
      ]
      ++ adminHosts;
      "443" = [
        haproxy
        monitor
      ]
      ++ adminHosts;
      "8080" = [ haproxy ];
      "8443" = [ haproxy ];
      "8081" = [ cfg.peer ];
    };
  };
}
