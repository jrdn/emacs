;;; -*- lexical-binding: t -*-
;;;
;;; FLYCHECK
;;;
;; flycheck's main .el lives in lisp/, not the repo root; explicit recipe so
;; elpaca doesn't inherit :files (:defaults) via order-functions.
(use-package flycheck
  :elpaca
  (:host
   github
   :repo "flycheck/flycheck"
   :files (:defaults "lisp/*.el"))
  :ensure nil
  :commands (global-flycheck-mode global)
  :config (global-flycheck-mode 0))

(use-package consult-flycheck
  :after (flycheck consult)
  :bind (("C-c ! !" . consult-flycheck)))

(use-package flycheck-posframe
  :if (display-graphic-p)
  :after (flycheck posframe)
  :commands (flycheck-posframe-mode)
  :config (flycheck-posframe-mode 1))

;; (use-package flycheck-projectile
;;   :after (flycheck projectile))

;; (use-package flycheck-aspell
;;   :after (flycheck))

;;;
;;; SMARTPARENS
;;;
(use-package smartparens
  :config
  (require 'smartparens-config)
  (smartparens-global-mode 1))

;;;
;;; LISP
;;;
(setq lisp-indent-offset nil)

;;;
;;; DOTENV
;;;
(use-package dotenv-mode
  :mode "\\.env\\..*\\'")


;;;
;;; TERRAFORM
;;;
(use-package terraform-mode
  :mode (rx ".tf$"))


;;;
;;; SHELL SCRIPTS
;;;
(setq sh-basic-offset 2)

;;;
;;; NIX
;;;
(use-package nix-mode
  :mode (rx ".nix$"))
;; (use-package nix-mode
;;   :mode (rx ".nix$")
;;   :custom
;;   (nixpkgs-fmt-cmd "alejandra")
;;   :config
;;   (nixpkgs-fmt-on-save-mode 1))

;; (use-package nix-ts-mode
;;   :after nix-mode)

;; (use-package nixfmt
;;   :after nix-mode
;;   :hook (nix-mode . nixfmt-on-save-mode)
;;   :custom
;;   (nixfmt-command "alajandra"))


;;;
;;; COMPILE
;;;
(require 'ansi-color)
(add-hook 'compilation-filter-hook 'ansi-color-compilation-filter)
(setq compilation-scroll-output t)


;;;
;;; Prettier
;;;
(use-package prettier
  ;; Loading this eagerly prints "Prettier restart complete." at startup.
  :commands (prettier-mode prettier-prettify))


;;;
;;; yasnippet
;;;
(use-package yasnippet
  :config (yas-global-mode 1))
