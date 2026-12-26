;;; -*- lexical-binding: t -*-
;;;
;;; PYTHON
;;;
(use-package python :ensure nil)


;;;
;;; TILT
;;;
(require 'python)

(define-derived-mode tiltfile-mode
  python-mode "tiltfile"
  "Major mode for Tilt Dev."
  (setq-local case-fold-search nil))

(add-to-list 'auto-mode-alist '("Tiltfile$" . tiltfile-mode))

(with-eval-after-load 'lsp-mode
  (add-to-list 'lsp-language-id-configuration
	       '(tiltfile-mode . "tiltfile"))

  (lsp-register-client
   (make-lsp-client :new-connection (lsp-stdio-connection `("tilt" "lsp" "start"))
                    :activation-fn (lsp-activate-on "tiltfile")
                    :server-id 'tilt-lsp)))
