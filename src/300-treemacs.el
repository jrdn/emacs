;;; -*- lexical-binding: t -*-
(use-package treemacs)

(use-package treemacs-magit
  :after (magit treemacs))

(use-package project-treemacs
  :after (treemacs project))

(use-package lsp-treemacs
  :after (treemacs lsp-mode)
  :config (lsp-treemacs-sync-mode 1))

(use-package treemacs-nerd-icons
  :after (treemacs nerd-icons))

(jrdn-elpaca-wait "treemacs")
