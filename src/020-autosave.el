;;; -*- lexical-binding: t -*-
;;;
;;; SUPER SAVE
;;;
;;; automatically save when leaving buffers
;;; https://github.com/bbatsov/super-save
;;;
(use-package super-save
  :commands (super-save-mode)
  :config
  (super-save-mode 1))
