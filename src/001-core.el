;;; -*- lexical-binding: t -*-
;;;
;;; PERSONAL KEYMAP
;;; Define my own keymap of useful stuff
;;; Set it into a weirdo prefix like <apps> or super or something
;;;
(setq jrdn--map (make-sparse-keymap))

;;;
;;; BASIC JUNK
;;;
(use-package emacs
  :ensure nil
  :bind (("M-o" . other-window))
  :custom
  ;; (initial-major-mode 'org-mode)
  (visible-bell t)
  (ring-bell-function #'ignore)
  (use-short-answers t)
  (use-dialog-box nil)
  (mouse-drag-copy-region t)
  (frame-resize-pixelwise t)
  (window-resize-pixelwise t)
  (even-window-sizes nil)
  (split-height-threshold nil)
  (split-width-threshold 160)
  (inhibit-startup-message t)
  (frame-inhibit-implied-resize t)
  (read-extended-command-predicate
   #'command-completion-default-include-p)
  (recentf-max-saved-items 100)
  (auto-revert-interval 1)
  (auto-revert-use-notify nil)

  :config
  (fset 'yes-or-no-p 'y-or-n-p)
  (line-number-mode 1)
  (column-number-mode 1)
  (global-auto-revert-mode 1)
  (recentf-mode 1)
  (transient-mark-mode 1)

  ;; enable commands which are disabled by default
  (put 'dired-find-alternate-file 'disabled nil)
  (put 'upcase-region 'disabled nil)
  (put 'downcase-region 'disabled nil)
  (put 'erase-buffer 'disabled nil)
  (put 'narrow-to-region 'disabled nil)

  ;; prefer utf8
  (prefer-coding-system 'utf-8))

;; elgrep writes ~/.emacs.d/elgrep-data.el on quit and can leave it modified.
(setq elgrep-data-file nil)
(with-eval-after-load 'elgrep
  (remove-hook 'kill-emacs-hook #'elgrep-save-elgrep-data-file)
  (when-let* ((buf (get-buffer "elgrep-data.el")))
    (kill-buffer buf)))


;;;
;;; BACKUPS, LOCKS, AND AUTO-SAVES
;;;
(setq
 backup-by-copying t
 delete-old-versions t
 kept-new-versions 5
 kept-old-versions 5
 version-control t)

(setq
 jrdn--backups-dir (file-name-as-directory (expand-file-name "~/.emacs.d/backups"))
 backup-directory-alist `(("." . ,jrdn--backups-dir))
 jrdn--saves-dir (file-name-as-directory (expand-file-name "~/.emacs.d/saves"))
 auto-save-file-name-transforms `((".*" ,jrdn--saves-dir t))

 lock-file-name-transforms '(("\\`/.*/\\([^/]+\\)\\'" "/var/tmp/\\1" t)))

(make-directory jrdn--backups-dir t)
(make-directory jrdn--saves-dir t)


;;;
;;; BASIC KEYBINDINGS
;;;
(global-unset-key (kbd "<f2>")) ;; don't really need 2C mode
(global-unset-key (kbd "<f3>")) ;; i use `C-x (` to start keyboard macros
(global-unset-key (kbd "<f4>")) ;; i use `C-x )` to end keyboard macros
(global-unset-key (kbd "<f10>")) ;; don't need a keyboard shortcut to open the menu
(global-unset-key (kbd "<f11>")) ;; don't need a shortcut for fullscreen
(global-unset-key (kbd "C-z")) ;; don't minimize/suspend emacs
(global-unset-key (kbd "C-x C-z")) ;; same as C-z


;;;
;;; SCROLLING
;;;
(use-package emacs
  :ensure nil
  :custom
  (scroll-step 1)
  (scroll-conservatively scroll-margin)
  (scroll-error-top-bottom t)
  (mouse-wheel-progressive-speed nil)
  (mouse-wheel-inhibit-click-time 0.1))

;;;
;;; CLIPBOARD
;;;
(use-package emacs
  :ensure nil
  :custom
  (select-enable-clipboard t)
  (mouse-yank-at-point t))

;;;
;;; UNIQUIFY
;;;
(require 'uniquify)
(setq
 uniquify-buffer-name-style 'forward
 uniquify-separator "/"
 uniquify-after-kill-buffer-p t
 uniquify-ignore-buffers-re "^\\*")


;;;
;;; HELPFUL
;;;
(use-package helpful
  :bind
  (("C-h f" . helpful-callable)
   ("C-h v" . helpful-variable)
   ("C-h k" . helpful-key)
   ("C-h x" . helpful-command)
   ("C-c C-d" . helpful-at-point)
   ("C-h F" . helpful-function)))


;;;
;;; with-prefix-arg
;;;
(defmacro with-prefix-arg (arg &rest body)
  "Execute BODY with `current-prefix-arg' bound to ARG.
Like C-u prefix, but programmatic. ARG is evaluated.

Examples:
  (with-prefix-arg 4 (call-interactively #\\='some-command))
  (with-prefix-arg \\='(4) (call-interactively #\\='other-command))"
  (declare (indent 1))
  `(let ((current-prefix-arg ,arg))
     ,@body))
