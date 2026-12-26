;;; -*- lexical-binding: t -*-
;;;
;;; TIMESTAMPS
;;;
(defconst jrdn-emacs-config-file
  (expand-file-name "../emacs.el"
                    (file-name-directory
                     (or load-file-name buffer-file-name)))
  "Path to the main Emacs config entrypoint in this repo.")

(defun jrdn--ts-z ()
  (format-time-string "%Y-%m-%dT%H:%M:%S.%2NZ" (current-time) t))

(defun insert-ts ()
  "Insert a UTC RFC3339-formatted timestamp."
  (interactive)
  (insert (jrdn--ts-z)))

(defun jrdn-reload-config ()
  "Reload the Emacs config entrypoint for this setup."
  (interactive)
  (let ((config (or user-init-file jrdn-emacs-config-file)))
    (load-file config)
    (message "Reloaded config from %s" config)))
