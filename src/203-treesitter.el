;;; -*- lexical-binding: t -*-
(require 'treesit)

;; Prefer tree-sitter-backed major modes when available, and install
;; grammars automatically on demand.
;; Disabled: it rebuilds `major-mode-remap-alist' on every `set-auto-mode',
;; dlopen()ing every grammar each time (~5s per find-file on macOS).
(use-package treesit-auto
  :disabled
  :custom
  (treesit-auto-install t)
  :config
  (global-treesit-auto-mode 1))

;; Manual tree-sitter setup for the grammars in ~/.emacs.d/tree-sitter.
;; A static remap avoids treesit-auto's per-file grammar probing.
(dolist (remap '((sh-mode . bash-ts-mode)
                 (css-mode . css-ts-mode)
                 (go-mode . go-ts-mode)
                 (html-mode . html-ts-mode)
                 (mhtml-mode . html-ts-mode)
                 (js-mode . js-ts-mode)
                 (javascript-mode . js-ts-mode)
                 (python-mode . python-ts-mode)
                 (ruby-mode . ruby-ts-mode)
                 (conf-toml-mode . toml-ts-mode)
                 (yaml-mode . yaml-ts-mode)))
  (add-to-list 'major-mode-remap-alist remap))

(add-to-list 'auto-mode-alist '("/go\\.mod\\'" . go-mod-ts-mode))

;; Preserve existing yaml-mode behavior when yaml-ts-mode is used.
(add-hook 'yaml-ts-mode-hook #'subword-mode)
