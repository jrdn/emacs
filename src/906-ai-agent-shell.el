;;; -*- lexical-binding: t -*-
(use-package agent-shell
  :config
  (with-eval-after-load 'agent-shell-pi
    (defun agent-shell-pi--welcome-message (config)
      (string-trim-left (shell-maker-welcome-message config) "\n"))))
