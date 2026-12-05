# shellcheck shell=bash
# Host-specific config for bootstrap/deploy.sh attic, which sources this
# file

push_secrets() {
  SECRETS_PATH="$(nix eval --impure --raw --expr '(builtins.getFlake (toString ./.)).inputs.nix-secrets.outPath')"
  SECRETS_FILE="$SECRETS_PATH/secrets/secrets.yaml"
  sops --decrypt --extract '["services"]["attic"]["server-token"]' "$SECRETS_FILE" \
    | push_secret /var/lib/attic/env atticd.service
}
