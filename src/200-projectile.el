;;; -*- lexical-binding: t -*-
;;;
;;; PROJECTILE
;;;
(use-package projectile
  :disabled
  :custom
  (projectile-switch-project-action #'projectile-dired)

  :config
  (projectile-mode 1)

  :bind
  ("C-c p" . projectile-command-map)
  ("s-p" . projectile-command-map))
