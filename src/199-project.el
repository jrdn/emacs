;;; -*- lexical-binding: t -*-
;;;
;;; PROJECT.EL
;;;
(use-package project
  :ensure nil
  :custom
  (project-list-file (expand-file-name "~/.emacs.d/projects"))
  (project-vc-extra-root-markers
   '(".projectile" ".dir-locals.el" "mise.toml" "Taskfile.yaml"))
  :init
  (keymap-set jrdn--map "p" project-prefix-map)
  :config
  (setq project-switch-commands
        '((project-find-file "Find file")
          (project-find-dir "Find dir")
          (consult-ripgrep "Ripgrep")
          (project-dired "Dired")
          (magit-project-status "Magit")
          (project-compile "Compile")))

  (defun copy-project-relative-file-name ()
    "Copy the current file's path relative to the project root."
    (interactive)
    (if-let* ((file (buffer-file-name))
              (project (project-current))
              (relative
               (file-relative-name file (project-root project))))
        (progn
          (kill-new relative)
          (message "Copied: %s" relative))
      (user-error
       "Current buffer is not visiting a file in a project"))))


(use-package consult-project-extra
  :after (consult project)
  :custom (consult-project-function #'consult-project-extra-project-fn)
  :bind
  (("C-c p f" . consult-project-extra-find)
   ("C-c p o" . consult-project-extra-find-other-window)))
