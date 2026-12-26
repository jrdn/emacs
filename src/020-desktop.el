;;; -*- lexical-binding: t -*-
;;;
;;; DESKTOP
;;;
;;; Restore the last session's frame position/size and buffers on startup.
;;; Stock defaults for now: saved to ~/.emacs.d/.emacs.desktop on exit and
;;; every `desktop-auto-save-timeout' seconds; frames via `desktop-restore-frames'.
;;;
(require 'desktop)
;;(desktop-save-mode 1)
(desktop-read)
