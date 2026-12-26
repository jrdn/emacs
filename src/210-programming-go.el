;;; -*- lexical-binding: t -*-
(defun jrdn--go-setup ()
  (lsp-deferred)
  (setq go-ts-mode-indent-offset 4)
  (setq-local tab-width 4))

(use-package go-mode
  :mode "\\.go\\'"
  :config
  (add-hook 'go-ts-mode-hook #'jrdn--go-setup)
  (add-hook 'go-mode-hook #'jrdn--go-setup))

(use-package go-fill-struct
  :after (go-mode))

(use-package flycheck-golangci-lint
  :after (flycheck go-mode))
