;;; -*- lexical-binding: t -*-
(use-package yaml-mode
  :mode "\\.yaml\\'"
  :hook ((yaml-mode . subword-mode)))

(use-package flycheck-yamllint
  :after (flycheck yaml-mode)
  :config
  (flycheck-yamllint-setup))
