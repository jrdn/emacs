;;; -*- lexical-binding: t -*-
;;;
;;; TUI.EL — minimal config for terminal (non-GUI) Emacs sessions
;;;

(let ((src (f-join (f-dirname (f-this-file)) "src")))
  (jrdn--load-config-files
   (--map
    (f-join src (concat it ".el"))
    '("000-machine"
     "001-core"
     "003-scratch"
     "003-which-key"
     "005-os"
     "020-autosave"
     "020-editorconfig"
     "020-expand-region"
     "020-multiple-cursors"
     "020-undo-tree"
     "030-avy"
     "030-dired"
     "030-search"
     "200-programming"
     "201-lsp"
     "203-treesitter"
     "210-programming-docker"
     "210-programming-go"
     "210-programming-python"
     "210-programming-web"
     "210-programming-yaml"
     "220-formatting"
     "230-autocomplete"
     "251-ediff"
     "250-git"
     "251-magit"
     "252-git-worktree"
     "900-mail"
     "300-ibuffer"
     "240-eshell"
     "241-terminal"
     "904-ai"
     "999-jrdn-keymap"))))

(menu-bar-mode -1)


;;;
;;; THEME
;;;
(use-package ef-themes)
(use-package doric-themes)
(use-package base16-theme)

(jrdn-elpaca-wait "tui themes")

(load-theme 'wombat t)



;;;
;;; COMPLETION
;;;
(use-package orderless
  :init
  (setq completion-styles '(orderless partial-completion basic)))

(use-package vertico
  :after (orderless)
  :init
  (vertico-mode t)
  :custom
  (enable-recursive-minibuffers t)
  (vertico-cycle t)
  :config
  (require 'vertico-flat)
  (vertico-flat-mode 1))

(use-package consult
  :bind (("C-x b" . consult-buffer)
         ("C-s"   . consult-line)
         ("M-y"   . consult-yank-pop)
         ("M-g g" . consult-goto-line)
         ("M-s r" . consult-ripgrep)
         ("M-s g" . consult-grep)
         ("M-s f" . consult-find))
  :config
  (setq consult-narrow-key "<"
        consult-preview-key nil)
  (consult-customize consult-theme :preview-key '(:debounce 0.3 any)))

(use-package embark
  :bind (("C-." . embark-act)
         ("C-M-." . embark-act)
         ("C-;" . embark-dwim)))

(use-package embark-consult
  :after (embark consult))


;;;
;;; COMPLETION POPUP (corfu in a terminal)
;;;
(use-package corfu-terminal
  :after corfu
  :config
  (corfu-terminal-mode 1)
  (global-corfu-mode 1))


;;;
;;; TERMINAL-SAFE KEYS
;;; Fallbacks for terminals without kitty keyboard protocol support.
;;;
;; kitty keyboard protocol: lets the terminal send C-=, C->, C-. etc. natively
;; (needs a supporting terminal, and `extended-keys' in tmux; see tmux.conf).
(use-package kkp
  :config
  (global-kkp-mode 1))

(global-set-key (kbd "C-c =") #'er/expand-region)
(global-set-key (kbd "C-c m n") #'mc/mark-next-like-this)
(global-set-key (kbd "C-c m p") #'mc/mark-previous-like-this)
(global-set-key (kbd "C-c m a") #'mc/mark-all-like-this)
(global-set-key (kbd "C-c m l") #'mc/edit-lines)
(global-set-key (kbd "C-c j") #'avy-goto-char-2)
