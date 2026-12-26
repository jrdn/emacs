;;; -*- lexical-binding: t -*-
;;;
;;; UNDO-TREE
;;;
(use-package undo-tree
  :bind (("C-c u" . undo-tree-visualize)
         ("C-x u" . undo-tree-visualize))
  :custom
  (undo-tree-history-directory-alist '(("." . "~/.emacs.d/undo")))
  :config
  (make-directory (expand-file-name "~/.emacs.d/undo") t)
  (global-undo-tree-mode t))
