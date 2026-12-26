;;; -*- lexical-binding: t -*-
;;;
;;; EDIFF
;;;
(use-package ediff :ensure nil
  :after (winner)
  :config
  (setq ediff-window-setup-function #'ediff-setup-windows-plain
        ediff-split-window-function #'split-window-horizontally
        ediff-diff-options "-w"))
