;;; -*- lexical-binding: t -*-
;;;
;;; TRAMP
;;;

;; most of this cribbed from:
;; https://coredumped.dev/2025/06/18/making-tramp-go-brrrr./

(setq remote-file-name-inhibit-locks t
  tramp-use-scp-direct-remote-copying t
  remote-file-name-inhibit-auto-save-visited t)

(setq tramp-copy-size-limit (* 1024 1024) ;; 1MB
  tramp-verbose 2)

(connection-local-set-profile-variables
  'remote-direct-async-process
  '((tramp-direct-async-process . t)))

(connection-local-set-profiles
  '(:application tramp :machine "server")
  'remote-direct-async-process)


(with-eval-after-load 'tramp
  (with-eval-after-load 'compile
    (remove-hook 'compilation-mode-hook #'tramp-compile-disable-ssh-controlmaster-options)))
