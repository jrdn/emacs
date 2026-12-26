;;; -*- lexical-binding: t -*-
(use-package org
  :mode ("\\.org\\'" . org-mode)
  :config
  (setq
   org-directory "~/org"
   org-default-notes-file (concat org-directory "/notes.org")
   org-startup-with-inline-images t
   org-hide-emphasis-markers t
   org-src-fontify-natively t
   org-babel-min-lines-for-block-output 0
   org-confirm-babel-evaluate nil)

  (org-babel-do-load-languages
   'org-babel-load-languages '((shell . t)))

  (setq org-capture-templates
        '(("j"
           "Journal"
           entry
           (file+datetree "~/org/notes.org")
           "* %?\n  %i\n  %a")
          ("w"
           "Weekly"
           entry
           (file+datetree "~/org/notes.org")
           "* %?"
           :tree-type week)
          ("m"
           "Meeting"
           entry
           (file+datetree "~/org/notes.org")
           "* MEETING %?  :meeting:\n  %i\n  %a")
          ("t"
           "TODO"
           entry
           (file+datetree "~/org/notes.org")
           "* TODO %?\n  %i\n  %a")))

  (keymap-set jrdn--map "c" #'org-capture))

(use-package org-superstar
  :after org
  :config (add-hook 'org-mode-hook (lambda () (org-superstar-mode 1))))


(use-package ob-restclient
  :after org)

(use-package ob-mermaid
  :after org
  :config (setq ob-mermaid-cli-path "/opt/homebrew/bin/mmdc"))

(use-package org-present
  :after org)

(defun org-toggle-emphasis-markers ()
  (interactive)
  (setq org-hide-emphasis-markers (not org-hide-emphasis-markers))
  (org-restart-font-lock))
