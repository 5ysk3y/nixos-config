# shellcheck shell=bash
# Host-specific config for bootstrap/deploy.sh ca
#
# The container starts from the lxc-staging image, on the service VLAN at
# 192.168.20.150, while ca's address is on the mgmt VLAN. So the first
# deploy installs the new generation for the next boot, and the container
# moves VLAN before that boot:
#   ACTION=boot TARGET=root@192.168.20.150 bootstrap/deploy.sh ca
#   then on Proxmox: net0 tag=10, and reboot the container
# Every deploy after that needs neither.

push_secrets() {
  SECRETS_PATH="$(nix eval --impure --raw --expr '(builtins.getFlake (toString ./.)).inputs.nix-secrets.outPath')"
  # The intermediate's private key, still encrypted with its password. The
  # two only meet on this host, in step-ca's credentials.
  sops --decrypt "$SECRETS_PATH/secrets/ca/intermediate_ca.key" \
    | push_secret /var/lib/step-ca-secrets/intermediate_key step-ca.service
  sops --decrypt "$SECRETS_PATH/secrets/ca/intermediate_password" \
    | push_secret /var/lib/step-ca-secrets/intermediate_password step-ca.service
}
