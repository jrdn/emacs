;;; -*- lexical-binding: t -*-
(require 'dired)
(setq
 dired-dwim-target t
 dired-recursive-copies 'always
 dired-recursive-deletes 'always)


(use-package dired-subtree
  :after (dired)
  :bind (:map dired-mode-map ("<tab>" . dired-subtree-toggle)))

(use-package dired-git-info
  :after (dired))

(use-package wdired
  :ensure nil
  :after (dired)
  :bind (:map dired-mode-map ("C-c w" . wdired-change-to-wdired-mode))
  :custom
  (wdired-allow-to-change-permissions t)
  (wdired-create-parent-directories t))

(use-package diredfl
  :after (dired)
  :config (diredfl-global-mode 1))

;; (use-package dirvish
;;   :after (dired))
