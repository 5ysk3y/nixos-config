{ config, ... }:
{
  sops = {
    age.keyFile = config.infra.host.age.keyFile;
    defaultSopsFile = "${config.infra.host.secretsPath}/secrets/secrets.yaml";
    defaultSopsFormat = "yaml";
  };
}
