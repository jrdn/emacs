;;; -*- lexical-binding: t -*-
;;;
;;; WHICH-KEY
;;;
(use-package which-key
  ;; Built in since Emacs 30. The ELPA copy is 3.6.0, which crashes in
  ;; `which-key--pad-column' when a description is wider than the column.
  :ensure nil
  :demand t
  :custom
  (which-key-idle-delay 0.1)
  :config
  (which-key-mode 1)
  (unless (display-graphic-p)
    (which-key-setup-minibuffer)))
