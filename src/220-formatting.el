;;; -*- lexical-binding: t -*-
;; (use-package aggressive-indent)
(defun indent-buffer ()
  (interactive)
  (unless (or buffer-read-only (minibufferp))
    (let ((inhibit-message t))
      (save-excursion
        (indent-region (point-min) (point-max))
        (delete-trailing-whitespace (point-min) (point-max))
        (untabify (point-min) (point-max))))))

;;;
;;; ELISP FORMATTING
;;;

(defvar-local jrdn--autofmt-idle-timer nil)

(defun jrdn--autofmt-cancel-timer ()
  (when (timerp jrdn--autofmt-idle-timer)
    (cancel-timer jrdn--autofmt-idle-timer)
    (setq jrdn--autofmt-idle-timer nil)))

(defun jrdn--autofmt-format-form ()
  (setq jrdn--autofmt-idle-timer nil)
  (when (buffer-live-p (current-buffer))
    (save-excursion
      (let ((beg
             (progn
               (beginning-of-defun 1)
               (point)))
            (end
             (progn
               (end-of-defun 1)
               (point))))
        ;; `elisp-autofmt-region' signals on a region with no sexp in it
        ;; (empty buffer => `characterp nil', blank => `user-error').
        (when (string-match-p
               "[^ \t\n\r]" (buffer-substring-no-properties beg end))
          (elisp-autofmt-region beg end))))))

(defun jrdn--autofmt-on-change (&rest _)
  (jrdn--autofmt-cancel-timer)
  (let ((buf (current-buffer)))
    (setq jrdn--autofmt-idle-timer
          (run-with-idle-timer
           0.8 nil
           (lambda ()
             (with-current-buffer buf
               (jrdn--autofmt-format-form)))))))

(define-minor-mode jrdn-elisp-autofmt-idle-mode
  "Format the current top-level elisp form after a short idle period."
  :lighter
  " ~fmt"
  (if jrdn-elisp-autofmt-idle-mode
      (add-hook 'after-change-functions #'jrdn--autofmt-on-change
                nil
                t)
    (progn
      (remove-hook 'after-change-functions #'jrdn--autofmt-on-change
                   t)
      (jrdn--autofmt-cancel-timer))))

(defun jrdn--elisp-autofmt-enable ()
  "Enable elisp-autofmt with use-package support."
  (require 'elisp-autofmt)
  (setq-local elisp-autofmt-load-packages-local
              (delete-dups
               (append
                elisp-autofmt-load-packages-local
                '("use-package-core"))))
  (add-hook 'before-save-hook #'elisp-autofmt-buffer nil t)
  (jrdn-elisp-autofmt-idle-mode 1))

(use-package elisp-autofmt
  :commands (elisp-autofmt-buffer elisp-autofmt-region)
  :hook (emacs-lisp-mode . jrdn--elisp-autofmt-enable)
  :bind (:map emacs-lisp-mode-map ("C-c C-f" . elisp-autofmt-buffer)))


;;;
;;; GENERAL FORMATTING (excludes elisp)
;;;
(use-package format-all
  :commands (format-all-buffer)
  :config
  (defun jrdn--format-all-enable-maybe ()
    "Enable format-all-mode unless this is emacs-lisp-mode."
    (unless (derived-mode-p 'emacs-lisp-mode)
      (format-all-mode 1)))
  (add-hook 'prog-mode-hook #'jrdn--format-all-enable-maybe))
