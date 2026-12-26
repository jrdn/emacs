;;; -*- lexical-binding: t -*-
;;;
;;; LSP
;;;
(use-package lsp-mode
  :commands (lsp-mode lsp-deferred)
  :hook ((lsp-mode . lsp-enable-which-key-integration))
  :custom
  (lsp-keymap-prefix "C-c l")
  (lsp-server-install-dir
   (file-name-as-directory (expand-file-name "~/.emacs.d/lsp")))
  (lsp-idle-delay 0.2)
  (lsp-completion-show-detail t)
  :config (lsp-headerline-breadcrumb-mode 1))

(use-package lsp-ui
  :after lsp-mode
  :custom
  (lsp-ui-peek-enable t)
  (lsp-ui-sideline-delay 0.2)
  (lsp-ui-doc-delay 0.2)
  (lsp-ui-doc-header t)
  (lsp-ui-doc-include-signature t)
  :config
  (setq
   lsp-ui-doc-enable (display-graphic-p)
   lsp-ui-doc-show-with-cursor (display-graphic-p))
  (define-key
   lsp-ui-mode-map
   [remap xref-find-definitions]
   #'lsp-ui-peek-find-definitions)
  (define-key
   lsp-ui-mode-map
   [remap xref-find-references]
   #'lsp-ui-peek-find-references))

(use-package consult-lsp
  :after (consult lsp-mode))
