# The SSH client config. Keys come from the YubiKey through gpg-agent
# (_gpg.nix), so no block names an IdentityFile. known_hosts is an ordinary
# file in ~/.ssh on each machine.
_: {
  programs.ssh = {
    enable = true;
    # Leaves out Home Manager's own `Host *` defaults, which it is phasing
    # out, so OpenSSH's defaults apply
    enableDefaultConfig = false;

    settings = {
      # Hybrid post-quantum key exchanges only, so a session recorded today
      # can't be decrypted later by a quantum computer. A server that offers
      # none of these fails to connect rather than falling back.
      "*".KexAlgorithms = [
        "mlkem768x25519-sha256"
        "sntrup761x25519-sha512"
        "sntrup761x25519-sha512@openssh.com"
      ];

      # Kitty and Ghostty set their own TERM, which most servers have no
      # terminfo entry for, so clear and Ctrl+L fail there. Every server
      # knows this one.
      "*".SetEnv.TERM = "xterm-256color";

      "github.com".User = "git";

      "mediaServer.home.arpa".User = "mediaRickie";
      "nexus.home.arpa".User = "truenas_admin";
      "ansiblePrime.home.arpa".User = "ansible";

      "proxmox.home.arpa" = {
        HostName = "192.168.10.10";
        User = "root";
      };

      "openwrt.home.arpa" = {
        User = "root";
        Port = 2224;
      };

      "webServer.home.arpa".User = "root";
    };
  };
}
