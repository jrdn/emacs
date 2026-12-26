;;; -*- lexical-binding: t -*-
(use-package casual
  :elpaca (:host github :repo "kickingvegas/casual" :files (:defaults "lisp/*.el" "docs/images"))
  :ensure nil
  :config
  (require 'mouse)
  (require 'hl-line)
  (require 'org)

  ;;; ELISP
  (keymap-set emacs-lisp-mode-map "M-m" #'casual-elisp-tmenu)


  ;;; DIRED
  (keymap-set dired-mode-map "C-o" #'casual-dired-tmenu)
  (keymap-set dired-mode-map "s" #'casual-dired-sort-by-tmenu)
  (keymap-set dired-mode-map "/" #'casual-dired-search-replace-tmenu)
  (keymap-set dired-mode-map "C-c e" #'casual-dired-elisp-tmenu)

  (add-hook 'dired-mode-hook 'hl-line-mode)
  (add-hook 'dired-mode-hook 'context-menu-mode)
  (add-hook 'dired-mode-hook 'dired-async-mode)
  (add-hook
   'dired-mode-hook
   (lambda () (setq-local mouse-1-click-follows-link 'double)))

  (keymap-set dired-mode-map "M-o" #'dired-omit-mode)
  (keymap-set dired-mode-map "E" #'wdired-change-to-wdired-mode)
  (keymap-set dired-mode-map "M-n" #'dired-next-dirline)
  (keymap-set dired-mode-map "M-p" #'dired-prev-dirline)
  (keymap-set dired-mode-map "]" #'dired-next-subdir)
  (keymap-set dired-mode-map "[" #'dired-prev-subdir)
  (keymap-set dired-mode-map "M-]" #'dired-next-marked-file)
  (keymap-set dired-mode-map "M-[" #'dired-prev-marked-file)
  (keymap-set
   dired-mode-map "A-M-<mouse-1>" #'browse-url-of-dired-file)
  (keymap-set dired-mode-map "<backtab>" #'dired-prev-subdir)
  (keymap-set dired-mode-map "TAB" #'dired-next-subdir)
  (keymap-set dired-mode-map "M-j" #'dired-goto-subdir)

  (defun casual-dired-context-menu-addons (menu click)
    "Customize context MENU with CLICK event."
    (easy-menu-add-item menu nil casual-dired-sort-menu)
    menu)

  (add-hook
   'context-menu-functions #'casual-dired-context-menu-addons)
  (add-hook 'dired-mode-hook 'context-menu-mode)


  ;;; EDIFF
  (casual-ediff-install)
  (add-hook
   'ediff-keymap-setup-hook
   (lambda () (keymap-set ediff-mode-map "C-o" #'casual-ediff-tmenu)))


  ;;; IBUFFER
  (require 'ibuffer)
  (keymap-set ibuffer-mode-map "C-o" #'casual-ibuffer-tmenu)
  (keymap-set ibuffer-mode-map "F" #'casual-ibuffer-filter-tmenu)
  (keymap-set ibuffer-mode-map "s" #'casual-ibuffer-sortby-tmenu)
  (keymap-set ibuffer-mode-map "{" #'ibuffer-backwards-next-marked)
  (keymap-set ibuffer-mode-map "}" #'ibuffer-forward-next-marked)
  (keymap-set ibuffer-mode-map "[" #'ibuffer-backward-filter-group)
  (keymap-set ibuffer-mode-map "]" #'ibuffer-forward-filter-group)
  (keymap-set ibuffer-mode-map "$" #'ibuffer-toggle-filter-group)

  (add-hook 'ibuffer-mode-hook #'hl-line-mode)
  (add-hook 'ibuffer-mode-hook #'ibuffer-auto-mode)
  (keymap-set
   ibuffer-mode-map "<double-mouse-1>" #'ibuffer-visit-buffer)
  (keymap-set
   ibuffer-mode-map
   "M-<double-mouse-1>"
   #'ibuffer-visit-buffer-other-window)
  (require 'hl-line)
  (require 'mouse)
  (add-hook 'ibuffer-mode-hook #'hl-line-mode)
  (add-hook 'ibuffer-mode-hook #'ibuffer-auto-mode)
  (keymap-set
   ibuffer-mode-map "<double-mouse-1>" #'ibuffer-visit-buffer)
  (keymap-set
   ibuffer-mode-map
   "M-<double-mouse-1>"
   #'ibuffer-visit-buffer-other-window)


  ;;; ORG
  (keymap-set org-mode-map "M-m" #'casual-org-tmenu)
  (keymap-set
   org-table-fedit-map "M-m" #'casual-org-table-fedit-tmenu))
