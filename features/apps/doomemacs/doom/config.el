;;; $DOOMDIR/config.el -*- lexical-binding: t; -*-

;; Place your private configuration here! Remember, you do not need to run 'doom
;; sync' after modifying this file!


;; Some functionality uses this to identify you, e.g. GPG configuration, email
;; clients, file templates and snippets.
(setq user-full-name "John Doe"
      user-mail-address "john@doe.com")

;; Doom exposes five (optional) variables for controlling fonts in Doom. Here
;; are the three important ones:
;;
;; + `doom-font'
;; + `doom-variable-pitch-font'
;; + `doom-big-font' -- used for `doom-big-font-mode'; use this for
;;   presentations or streaming.
;;
;; They all accept either a font-spec, font string ("Input Mono-12"), or xlfd
;; font string. You generally only need these two:
;; (setq doom-font (font-spec :family "monospace" :size 12 :weight 'semi-light)
;;       doom-variable-pitch-font (font-spec :family "sans" :size 13))

;; There are two ways to load a theme. Both assume the theme is installed and
;; available. You can either set `doom-theme' or manually load a theme with the
;; `load-theme' function. This is the default:
(setq doom-theme 'doom-dracula)

;; If you use `org' and don't want your org files in the default location below,
;; change `org-directory'. It must be set before org loads!
(setq org-directory "~/org/")

;; This determines the style of line numbers in effect. If set to `nil', line
;; numbers are disabled. For relative line numbers, set this to `relative'.
(setq display-line-numbers-type 'relative)


;; Here are some additional functions/macros that could help you configure Doom:
;;
;; - `load!' for loading external *.el files relative to this one
;; - `use-package!' for configuring packages
;; - `after!' for running code after a package has loaded
;; - `add-load-path!' for adding directories to the `load-path', relative to
;;   this file. Emacs searches the `load-path' when you load packages with
;;   `require' or `use-package'.
;; - `map!' for binding new keys
;;
;; To get information about any of these functions/macros, move the cursor over
;; the highlighted symbol at press 'K' (non-evil users must press 'C-c c k').
;; This will open documentation for it, including demos of how they are used.
;;
;; You can also try 'gd' (or 'C-c c d') to jump to their definition and see how
;; they are implemented.

(require 'gnus-dired)
;; make the `gnus-dired-mail-buffers' function also work on
;; ;; message-mode derived modes, such as mu4e-compose-mode
(defun gnus-dired-mail-buffers ()
  "Return a list of active message buffers."
    (let (buffers)
      (save-current-buffer
         (dolist (buffer (buffer-list t))
            (set-buffer buffer)
               (when (and (derived-mode-p 'message-mode)
                   (null message-sent-message-via))
               (push (buffer-name buffer) buffers))))
            (nreverse buffers)))

(setq gnus-dired-mail-mode 'mu4e-user-agent)
(add-hook 'dired-mode-hook 'turn-on-gnus-dired-mode)

(setq initial-major-mode 'conf-mode)
(global-visual-line-mode t)

(setq confirm-kill-emacs nil)

(defvar my/frame-alpha-background 80
  "Background opacity of frames, as a percentage.")

(set-frame-parameter nil 'alpha-background my/frame-alpha-background)
(add-to-list 'default-frame-alist `(alpha-background . ,my/frame-alpha-background))

;; Opacity covers the whole frame, so a frame turns solid while any of its
;; windows shows a magit buffer, and goes back to translucent afterwards.
(defun my/magit-solid-background (frame)
  (let ((alpha (if (seq-some (lambda (window)
                               (with-current-buffer (window-buffer window)
                                 (derived-mode-p 'magit-mode)))
                             (window-list frame 'no-minibuf))
                   100
                 my/frame-alpha-background)))
    (unless (eql (frame-parameter frame 'alpha-background) alpha)
      (set-frame-parameter frame 'alpha-background alpha))))

(add-hook 'window-buffer-change-functions #'my/magit-solid-background)

(after! lsp-mode
  (setq lsp-diagnostics-provider :flycheck))

(after! flycheck
  (flycheck-add-mode 'statix 'nix-mode))

(after! nix-mode
  (add-hook 'nix-mode-hook #'lsp-deferred)
  (add-hook 'nix-mode-hook
            (lambda ()
              (add-to-list 'flycheck-disabled-checkers 'nix)
              (setq-local company-idle-delay 0.1))))

(after! lsp-nix
  (let* ((repo (or (getenv "NIXOS_CONFIG")
                    (expand-file-name "~/nixos-config")))
         (flake (format "(builtins.getFlake \"%s\")" repo))
         (is-darwin (eq system-type 'darwin))
         (system (if is-darwin "aarch64-darwin" "x86_64-linux")))
    (setq lsp-nix-nixd-server-path "nixd"
          lsp-nix-nixd-formatting-command ["nixfmt"]
          lsp-nix-nixd-nixpkgs-expr (format "%s.legacyPackages.%s" flake system) 
          lsp-disabled-clients '((nix-mode . nix-nil))
          lsp-nix-nixd-nixos-options-expr
          (if is-darwin
              (format "%s.darwinConfigurations.macbook.options" flake)
            (format "%s.nixosConfigurations.gibson.options" flake))
          lsp-nix-nixd-home-manager-options-expr
          (if is-darwin
              (format "%s.darwinConfigurations.macbook.options.home-manager.users.type.getSubOptions []" flake)
            (format "%s.nixosConfigurations.gibson.options.home-manager.users.type.getSubOptions []" flake)))))

(remove-hook 'markdown-mode-hook #'pretty-symbols-mode)
(set-fontset-font t 'unicode "Noto Color Emoji" nil 'append)
(set-fontset-font t 'emoji (font-spec :family "Noto Color Emoji") nil 'prepend)

(remove-hook 'company-mode-hook #'company-box-mode)

(setq-default line-spacing 0.2)
(set-language-environment "UTF-8")
(set-default-coding-systems 'utf-8)
(prefer-coding-system 'utf-8)

(setq mac-option-modifier 'meta
      mac-command-modifier 'super
      mac-right-option-modifier 'none)

;; Diff colours after GitHub's colour-blind dark theme: blue for added lines,
;; orange for removed ones, and the normal text colour on both. The tints are
;; GitHub's blue (#388bfd) and orange (#db6d28) blended over the theme
;; background at 15% (line), 30% (current hunk) and 45% (changed words).
(after! magit
  (setq magit-diff-refine-hunk 'all))   ; word-level highlights in every hunk

(custom-set-faces!
  `(line-number-current-line :foreground ,(doom-color 'green) :weight bold)

  '(magit-section-highlight           :background "#1b2330")
  '(magit-diff-context-highlight      :background "#1b2330")
  '(magit-diff-hunk-heading           :foreground "#9fb1c1" :background "#1f2a38")
  '(magit-diff-hunk-heading-highlight :foreground "#dce6f0" :background "#263445")

  `(magit-diff-added             :foreground ,(doom-color 'fg) :background "#2a3954")
  `(magit-diff-added-highlight   :foreground ,(doom-color 'fg) :background "#2d4772" :extend t)
  `(magit-diff-removed           :foreground ,(doom-color 'fg) :background "#433434")
  `(magit-diff-removed-highlight :foreground ,(doom-color 'fg) :background "#5e3e32" :extend t)
  '(diff-refine-added            :background "#335a99" :inverse-video nil)
  '(diff-refine-removed          :background "#7a4930" :inverse-video nil)
  '(magit-diffstat-added         :foreground "#58a6ff")
  '(magit-diffstat-removed       :foreground "#f0883e")

  ;; plain diff-mode buffers and the fringe markers in edited files
  `(diff-added   :foreground ,(doom-color 'fg) :background "#2a3954")
  `(diff-removed :foreground ,(doom-color 'fg) :background "#433434")
  '(diff-hl-insert :foreground "#58a6ff" :background "#58a6ff")
  '(diff-hl-delete :foreground "#f0883e" :background "#f0883e"))
 
;; increase character limit for max summary length
(after! git-commit
  (setq git-commit-summary-max-length 72
        git-commit-fill-column 72))

;; TRAMP Stuffs
(setq tramp-default-method "ssh")          ; faster than the default scp
(setq remote-file-name-inhibit-cache nil)  ; cache aggressively
(setq tramp-completion-reread-directory-timeout nil)

(defun my/open-control-node ()
  (interactive)
  (find-file "/ssh:ansiblePrime.home.arpa:/home/ansible/ansible"))

(map! :leader
      :desc "Control node files" "o a" #'my/open-control-node)

(after! vterm
  (defun my/control-node-vterm ()
    (interactive)
    (let ((default-directory "/ssh:ansiblePrime.home.arpa:/home/ansible/ansible"))
      (vterm "*ansible-prime*")))

  (map! :leader
        :desc "Control node terminal" "o t" #'my/control-node-vterm))

(after! clipetty
  (define-advice clipetty-cut (:around (orig-fn string &rest args) +my/only-explicit-yank-a)
    "Only forward kills to the system clipboard (via OSC 52) for an
explicit evil yank (y, yy, visual y). Deletes/changes still populate
evil's unnamed register locally but no longer touch the clipboard."
    (when (eq this-command 'evil-yank)
      (apply orig-fn string args))))

(after! (:and company nix-mode)
  (set-company-backend! 'nix-mode 'company-capf))
