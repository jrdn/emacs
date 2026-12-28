;;; -*- lexical-binding: t -*-
(setq jg--shell-preference
      '("/opt/homebrew/bin/zsh"
        "/usr/local/bin/zsh"
        "/opt/homebrew/bin/bash"
        "/usr/local/bin/bash"
        "/bin/zsh"
        "/bin/bash"))

(setq shell-file-name
      (or (-first #'f-file? jg--shell-preference)
          ;; None of those exist on Windows.
          (executable-find "pwsh")
          (executable-find "powershell")
          shell-file-name))

;;;;;;;;;;;;;;
;;; ESHELL ;;;
;;;;;;;;;;;;;;
(require 'eshell)
(require 'em-smart)

(setq
 eshell-cd-on-directory t
 eshell-destroy-buffer-when-process-dies t
 eshell-error-if-no-glob t
 eshell-hist-ignoredups t
 eshell-history-size 8192
 eshell-list-files-after-cd t
 eshell-save-history-on-exit t
 eshell-scroll-to-bottom-on-input 'this)

(defun jrdn--eshell-new ()
  (interactive)
  (with-prefix-arg '(4) (call-interactively #'eshell)))

(keymap-set jrdn--map "{" #'jrdn--eshell-new)

;;;;;;;;;;;
;;; EAT ;;;
;;;;;;;;;;;
(use-package eat
  :config
  ;; For `eat-eshell-mode'.
  (add-hook 'eshell-load-hook #'eat-eshell-mode)
  ;; For `eat-eshell-visual-command-mode'.
  (add-hook 'eshell-load-hook #'eat-eshell-visual-command-mode))
