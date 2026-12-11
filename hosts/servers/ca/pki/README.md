# ca's public PKI files

`system.nix` reads three files from here. None is secret, and none exists
until the new root has been made on its YubiKey:

| File | What it is |
|---|---|
| `root_ca.crt` | The new root certificate, self-signed on the YubiKey |
| `intermediate_ca.crt` | step-ca's intermediate, signed by that root: `pathlen:0`, permitted DNS `home.arpa`, all IPs excluded |
| `admin.pub.json` | The admin provisioner's public JWK (`step crypto jwk create`). Its private half stays on my machines. |

The intermediate's private key and its password live in nix-secrets
(`secrets/ca/`) and are pushed by `bootstrap/servers/ca.sh`.

Until these files exist, `ca` doesn't evaluate.
