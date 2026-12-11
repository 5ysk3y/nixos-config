# step-ca, the home network's private ACME CA. Hosts renew their own
# certificates from it instead of receiving them from ansible.
#
# It signs with an intermediate that the offline root (on a YubiKey) signed.
# The intermediate is name-constrained to home.arpa, so even this host
# can't issue a certificate other names would trust. Its key (encrypted)
# and the key's password are pushed by bootstrap/servers/ca.sh from
# nix-secrets, as root-only files outside the Nix store. This host has no
# age key and no sops-nix module.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.features.servers.stepCa;
  secretsDir = "/var/lib/step-ca-secrets";
  certsDir = "/etc/step-ca/certs";

  # 60 days. Proxmox and PBS renew only when fewer than 30 days remain, so
  # a shorter lifetime would have them renewing every day, and a CA outage
  # would leave them less than a month to recover.
  leafLifetime = "1440h";

  # For the Zabbix item below: when the intermediate expires, as a Unix
  # time. Nothing else would warn before it runs out.
  intermediateNotAfter = pkgs.writeShellScript "step-ca-intermediate-notafter" ''
    end="$(${lib.getExe pkgs.openssl} x509 -noout -enddate -in ${certsDir}/intermediate_ca.crt)"
    ${pkgs.coreutils}/bin/date -d "''${end#notAfter=}" +%s
  '';
in
{
  options.features.servers.stepCa = {
    dnsName = lib.mkOption {
      type = lib.types.str;
      example = "ca.home.arpa";
      description = "The name clients reach the CA at, which its own TLS certificate carries.";
    };
    rootCert = lib.mkOption {
      type = lib.types.path;
      description = "The root CA certificate (public).";
    };
    intermediateCert = lib.mkOption {
      type = lib.types.path;
      description = "The intermediate CA certificate (public), signed by the root.";
    };
    adminKey = lib.mkOption {
      type = lib.types.path;
      description = ''
        The public JWK of the admin provisioner, for certificates issued by
        hand with `step ca certificate`, such as nexus's. Its private key
        stays on the admin machines and is never given to the CA.
      '';
    };
    clients = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "Addresses allowed to reach the CA on port 443.";
    };
  };

  config = {
    environment.etc = {
      "step-ca/certs/root_ca.crt".source = cfg.rootCert;
      "step-ca/certs/intermediate_ca.crt".source = cfg.intermediateCert;
    };

    services.step-ca = {
      enable = true;
      # 443, so clients' directory URL needs no port
      address = "0.0.0.0";
      port = 443;
      intermediatePasswordFile = "${secretsDir}/intermediate_password";
      settings = {
        root = "${certsDir}/root_ca.crt";
        crt = "${certsDir}/intermediate_ca.crt";
        # The service runs as a dynamic user, which can't read the root-only
        # file the deploy pushes, so systemd hands it over as a credential
        key = "/run/credentials/step-ca.service/intermediate_key";
        dnsNames = [ cfg.dnsName ];
        commonName = cfg.dnsName;
        logger.format = "text";
        db = {
          type = "badgerv2";
          dataSource = "/var/lib/step-ca/db";
        };
        authority = {
          # On top of the intermediate's name constraints
          policy.x509 = {
            allow.dns = [ "*.home.arpa" ];
            allowWildcardNames = false;
          };
          provisioners = [
            {
              type = "ACME";
              name = "acme";
              challenges = [ "http-01" ];
              claims = {
                defaultTLSCertDuration = leafLifetime;
                maxTLSCertDuration = leafLifetime;
              };
            }
            {
              type = "JWK";
              name = "admin";
              key = lib.importJSON cfg.adminKey;
              claims = {
                defaultTLSCertDuration = leafLifetime;
                # nexus's certificate is imported by hand once a year
                maxTLSCertDuration = "8760h";
              };
            }
          ];
        };
      };
    };

    systemd.services.step-ca.serviceConfig.LoadCredential = [
      "intermediate_key:${secretsDir}/intermediate_key"
    ];

    features.system.firewallAllowlist."443" = cfg.clients;

    services.zabbixAgent.settings.UserParameter = "stepca.intermediate.notafter,${intermediateNotAfter}";
  };
}
