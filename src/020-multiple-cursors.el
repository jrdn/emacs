;;; -*- lexical-binding: t -*-
;;;
;;; MULTIPLE CURSORS
;;; https://github.com/magnars/multiple-cursors.el
;;;
(use-package multiple-cursors
  :bind (("C->" . mc/mark-next-like-this)
          ("C-<" . mc/mark-previous-like-this)
          ("C-c C-<" . mc/mark-all-like-this)
          ("C-c C-." . mc/mark-all-dwim)
          ("C-S-c C-S-c" . mc/edit-lines)))
