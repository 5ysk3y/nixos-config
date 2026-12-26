;; -*- no-byte-compile: t; -*-
;;; $DOOMDIR/packages.el

;; Doom's packages to add or disable. Home Manager runs `doom sync' when this
;; file changes (installDoomEmacs in the feature's _module.nix).

;; Nix provides vterm, with its native module already built (epkgs.vterm in
;; the feature's _module.nix), so straight.el mustn't build its own
(package! vterm :disable t)
;; The Kitty keyboard protocol, which the tty module turns on in terminal frames
(package! kkp :disable t)
