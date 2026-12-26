;;; -*- lexical-binding: t -*-
(use-package avy
  :bind (("M-g l" . avy-goto-line)
         ("M-g g" . avy-goto-line)

         ("M-g c" . avy-goto-char)
         ("C-:" . avy-goto-char)
         ("M-g 1" . avy-goto-char)

         ("M-g 2" . avy-goto-char-2)
         ("C-'" . avy-goto-char-2)

         ("M-g W" . avy-goto-word-0)
         ("M-g w" . avy-goto-word-1)

         ("M-g G" . avy-goto-char-timer)
         ("M-G" . avy-goto-char-timer)
	 )
  :custom
  (avy-all-windows t))

