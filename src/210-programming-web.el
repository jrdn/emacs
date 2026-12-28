;;; -*- lexical-binding: t -*-
(defun jrdn--json-setup ()
  (setq js-indent-level 2))

(use-package json-mode
  :mode "\\.json\\'"
  :config
  (add-hook 'json-mode-hook #'jrdn--json-setup)
  (add-hook 'json-ts-mode-hook #'jrdn--json-setup))
