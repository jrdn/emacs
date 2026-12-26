;;; -*- lexical-binding: t -*-
(use-package savehist
  :ensure nil
  :init
  (savehist-mode 1))

(use-package corfu
  :bind
  (("M-/" . completion-at-point)
   ("C-SPC" . set-mark-command)
   ("C-@" . set-mark-command)
   :map corfu-map
   ("C-SPC" . set-mark-command)
   ("C-@" . set-mark-command))
  :custom
  (corfu-cycle t)
  (corfu-auto t)
  (corfu-auto-prefix 2)
  (corfu-auto-delay 0.2)
  (corfu-preselect 'valid)
  (corfu-quit-at-boundary t)
  (corfu-quit-no-match t)
  (corfu-preview-current nil)
  :config
  (when (display-graphic-p)
    (global-corfu-mode 1))
  (defun jrdn/corfu-disable-in-minibuffer ()
    "Avoid Corfu key handling in minibuffer commands like Consult/M-x."
    (when (bound-and-true-p corfu-mode)
      (corfu-mode -1)))
  (add-hook 'minibuffer-setup-hook #'jrdn/corfu-disable-in-minibuffer)

  (require 'corfu-history)
  (corfu-history-mode 1)
  (add-to-list 'savehist-additional-variables 'corfu-history)

  (when (display-graphic-p)
    (require 'corfu-popupinfo)
    (setq corfu-popupinfo-delay '(0.3 . 0.2))
    (corfu-popupinfo-mode 1)))

(use-package cape
  :after corfu
  :init
  (defun jrdn/completion-super-capf ()
    "LSP/snippet first, then file and dabbrev fallback."
    (let ((capfs (delq nil
                       (list (when (and (bound-and-true-p lsp-mode)
                                        (fboundp 'lsp-completion-at-point))
                               #'lsp-completion-at-point)
                             (when (fboundp 'yasnippet-capf)
                               #'yasnippet-capf)
                             #'cape-file
                             #'cape-dabbrev))))
      (when capfs
        (funcall (apply #'cape-capf-super capfs)))))

  (defun jrdn/configure-completion-capf ()
    (setq-local completion-at-point-functions
                (list #'jrdn/completion-super-capf)))

  :hook
  (prog-mode . jrdn/configure-completion-capf)
  (text-mode . jrdn/configure-completion-capf))

(use-package yasnippet-capf
  :after yasnippet)

(use-package kind-icon
  :if (display-graphic-p)
  :after corfu
  :custom
  (kind-icon-default-face 'corfu-default)
  :config
  (add-to-list 'corfu-margin-formatters #'kind-icon-margin-formatter))

(with-eval-after-load 'lsp-mode
  (setq lsp-completion-provider :capf))
