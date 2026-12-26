;; -*- lexical-binding: t; -*-

(global-unset-key (kbd "s-t"))

(use-package emacs
  :ensure nil
  :bind
  (:map
   jrdn--map
   (":" . eval-expression)
   ("." . gptel-menu)

   ("o" . obsidian-jump)
   ("s" . window-toggle-side-windows)
   ("+" . jrdn-balance-main-windows)


   ("g" . magit-status)
   ("G" . gh-prs)
   ("x" . execute-extended-command)
   ("c" . org-capture)
   ("{" . eshell))

  :config
  ;; different operating systems should have different prefixes
  (global-set-key (kbd "<apps>") jrdn--map)
  (global-set-key (kbd "C-c C-c") jrdn--map)
  (global-set-key (kbd "C-c c") jrdn--map)
  (global-set-key (kbd "s-x") jrdn--map)
  (global-set-key (kbd "s-t") jrdn--map)

  (when (eq system-type 'gnu/linux)
    (global-set-key (kbd "<XF86MenuKB>") jrdn--map)))


;;;
;;; Other personal keymap changes
;;;
(use-package emacs
  :ensure nil
  :bind
  ("C-t" . consult-buffer)
  ("M-t" . ibuffer)
  ("<f5>" . compile)
  ("C-c g" . magit-status))
