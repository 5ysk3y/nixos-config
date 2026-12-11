_:

{
  security = {
    pki = {
      certificates = [
        (builtins.readFile ./certs/root-ca-2026.crt)
      ];
    };
  };
}
