;;; -*- lexical-binding: t -*-
;;;
;;; WARNINGS
;;; New versions of emacs sure seem to love warning about things I'm not sure I care about most of the time.
;;;
;; (require 'warnings)
;; (add-to-list 'warning-suppress-log-types '(lsp-mode))
;; (add-to-list 'warning-suppress-types '(lsp-mode))
;; (add-to-list 'warning-suppress-log-types '(emacs))
;; (add-to-list 'warning-suppress-types '(emacs))
;; (add-to-list 'warning-suppress-log-types '(comp))
;; (add-to-list 'warning-suppress-types '(comp))

(setq warning-minimum-level :error)


;;;
;;; BATTERY
;;;
(when (display-graphic-p)
  (require 'battery)
  (display-battery-mode 1))

;;;
;;; CUSTOM
;;;
(setq custom-file (expand-file-name "~/.emacs.d/custom.el"))
(unless (file-exists-p custom-file)
  (write-region "" nil custom-file))
(load-file custom-file)

;;;
;;; SETUP PACKAGE MANAGEMENT (elpaca)
;;;

(defvar elpaca-installer-version 0.12)
(defvar elpaca-directory
  (expand-file-name "elpaca/" user-emacs-directory))
(defvar elpaca-builds-directory
  (expand-file-name "builds/" elpaca-directory))
(defvar elpaca-sources-directory
  (expand-file-name "sources/" elpaca-directory))
(defvar elpaca-order
  '(elpaca
    :repo "https://github.com/progfolio/elpaca.git"
    :ref nil
    :depth 1
    :inherit ignore
    :files (:defaults "elpaca-test.el" (:exclude "extensions"))
    :build (:not elpaca-activate)))
(let* ((repo (expand-file-name "elpaca/" elpaca-sources-directory))
       (build (expand-file-name "elpaca/" elpaca-builds-directory))
       (order (cdr elpaca-order))
       (default-directory repo))
  (add-to-list
   'load-path
   (if (file-exists-p build)
       build
     repo))
  (unless (file-exists-p repo)
    (make-directory repo t)
    (when (<= emacs-major-version 28)
      (require 'subr-x))
    (condition-case-unless-debug err
        (if-let* ((buffer
                   (pop-to-buffer-same-window "*elpaca-bootstrap*"))
                  ((zerop
                    (apply #'call-process
                           `("git" nil ,buffer t "clone" ,@
                             (when-let* ((depth
                                          (plist-get order :depth)))
                               (list
                                (format "--depth=%d" depth)
                                "--no-single-branch"))
                             ,(plist-get order :repo) ,repo))))
                  ((zerop
                    (call-process "git"
                                  nil
                                  buffer
                                  t
                                  "checkout"
                                  (or (plist-get order :ref) "--"))))
                  (emacs
                   (concat invocation-directory invocation-name))
                  ((zerop
                    (call-process
                     emacs
                     nil
                     buffer
                     nil
                     "-Q"
                     "-L"
                     "."
                     "--batch"
                     "--eval"
                     "(byte-recompile-directory \".\" 0 'force)")))
                  ((require 'elpaca))
                  ((elpaca-generate-autoloads "elpaca" repo)))
            (progn
              (message "%s" (buffer-string))
              (kill-buffer buffer))
          (error
           "%s"
           (with-current-buffer buffer
             (buffer-string))))
      ((error)
       (warn "%s" err)
       (delete-directory repo 'recursive))))
  (unless (require 'elpaca-autoloads nil t)
    (require 'elpaca)
    (elpaca-generate-autoloads "elpaca" repo)
    (let ((load-source-file-function nil))
      (load "./elpaca-autoloads"))))
(add-hook 'after-init-hook #'elpaca-process-queues)
(elpaca `(,@elpaca-order))

(elpaca elpaca-use-package (elpaca-use-package-mode))

(elpaca-wait)

(setq use-package-always-ensure t)

(define-error 'jrdn-config-deferred "Config file deferred" 'error)

(defmacro jrdn-elpaca-wait (label)
  "Like elpaca-wait but logs LABEL to *Messages* so hangs are identifiable."
  `(progn
     (message "[elpaca-wait] %s..." ,label)
     (elpaca-wait)
     (message "[elpaca-wait] %s done" ,label)))


;;;
;;; Install and load common dependencies
;;;
(use-package async :demand t)
(use-package dash :demand t)
(use-package f :demand t)
(use-package s :demand t)
(jrdn-elpaca-wait "core deps (async/dash/f/s)")

;; compat 31+ is required by magit, corfu, vertico, consult, embark, etc.
;; Emacs 30 bundles compat 30.1.9999 which fails version checks — install from ELPA.
;; transient 0.7.8+ is required by gptel; Emacs 30 bundles 0.7.2.2.
;; Both must be installed before any dependent packages are queued.
(use-package compat :demand t)
(use-package transient :demand t)
(jrdn-elpaca-wait "compat + transient")


;;; Load the rest of my config
(defvar jrdn-private-dir (expand-file-name "~/.config/emacs-private")
  "Directory of private, numbered config files (NNN-name.el).
They load in numeric order along with the files in src/, after any src/ file
with the same number.")

(defun jrdn--list-config-files (dir)
  "List the config files in DIR."
  (f-files dir (lambda (f) (and (s-suffix? ".el" f) (not (s-prefix? "x" (f-filename f)))))))

(defun jrdn--sort-config-fn (a b)
  (< (string-to-number (-first-item (s-split "-" (f-filename a))))
     (string-to-number (-first-item (s-split "-" (f-filename b))))))

(defun jrdn--load-config-files (files)
  "Load FILES and those in `jrdn-private-dir' in numeric order."
  (when (f-dir? jrdn-private-dir)
    (setq files (append files (jrdn--list-config-files jrdn-private-dir))))
  (-each
   (-sort #'jrdn--sort-config-fn files)
   (lambda (f)
     (message "Loading config: %s" f)
     (condition-case err
         (load-file f)
       (jrdn-config-deferred
        (message "Deferred: %s" (f-filename f)))
       (error
        (message "ERROR loading %s: %s"
                 f
                 (error-message-string err)))))))

(if (display-graphic-p)
    (jrdn--load-config-files
     (jrdn--list-config-files (f-join (f-dirname (f-this-file)) "src")))
  (load-file (f-join (f-dirname (f-this-file)) "tui.el")))

(message "Done loading main config")
(jrdn-elpaca-wait "all config packages")

;;; Load private configs
(defun load-file-if-exists (path)
  (when (f-file-p (f-expand path))
    (message path)
    (load-file path)))

(load-file-if-exists "~/.emacs.d/private.el")
(load-file-if-exists "~/.config/private.el")

(message "Done loading private config")

(setenv "name" nil)
(setenv "LC_ALL" nil)

(when (display-graphic-p)
  (server-start))

(message "Config loaded from %s" load-file-name)
(message "READY")
