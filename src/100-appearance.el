;;; -*- lexical-binding: t -*-
(if (fboundp 'tool-bar-mode)
    (tool-bar-mode -1))
(if (fboundp 'scroll-bar-mode)
    (scroll-bar-mode -1))

(unless (is-mac)
  (if (fboundp 'menu-bar-mode)
      (menu-bar-mode -1)))

(setq switch-to-buffer-obey-display-actions t)

;;;;;;;;;;;;;;;;;;
;;; NERD-ICONS ;;;
;;;;;;;;;;;;;;;;;;
(use-package nerd-icons)
(use-package nerd-icons-dired
  :if (display-graphic-p)
  :hook (dired-mode . nerd-icons-dired-mode))
(use-package nerd-icons-ibuffer
  :if (display-graphic-p)
  :hook (ibuffer-mode . nerd-icons-ibuffer-mode))


;;;;;;;;;;;;;;;;;;;;
;;; HL LINE MODE ;;;
;;;;;;;;;;;;;;;;;;;;
(use-package hl-line
  :ensure nil
  :config (add-hook 'prog-mode-hook #'hl-line-mode))


;;;;;;;;;;;;;;;;;;;;;;;
;;; BALANCE-WINDOWS ;;;
;;;;;;;;;;;;;;;;;;;;;;;
(defun jrdn-side-window--preserve-size (window)
  "Preserve WINDOW's current size when it is a side window."
  (pcase (window-parameter window 'window-side)
    ((or 'left 'right) (window-preserve-size window t t))
    ((or 'top 'bottom) (window-preserve-size window nil t))))

(defun jrdn-balance-main-windows ()
  (interactive)
  "Balance the main window area without resizing side windows."
  (dolist (window (window-list nil 'no-minibuffer))
    (jrdn-side-window--preserve-size window))
  (balance-windows (window-main-window)))

(use-package balanced-windows
  :bind (:map jrdn--map ("w" . jrdn-side-window-to-window))
  :config
  ;; Balance only the main window area, leaving side windows untouched.
  (advice-add
   'balanced-windows--advice
   :override (lambda (&rest _) (jrdn-balance-main-windows)))
  (balanced-windows-mode +1))


;;;;;;;;;;;;;;;;;;;;
;;; Side Windows ;;;
;;;;;;;;;;;;;;;;;;;;
(defun jrdn-side-window-to-window ()
  "Convert the selected side window into a regular window."
  (interactive)
  (unless (window-parameter nil 'window-side)
    (user-error "Not a side window"))
  (let ((buffer (window-buffer)))
    (delete-window)
    (select-window (display-buffer buffer '(display-buffer-pop-up-window)))))

(defun jrdn-window-to-side-window (&optional side slot)
  "Convert the selected window into a side window on SIDE (default right)."
  (interactive)
  (let ((buffer (window-buffer)))
    (delete-window)
    (select-window
     (display-buffer-in-side-window
      buffer
      `((side . ,(or side 'right))
        (slot . ,(or slot 0)))))))

(defun jrdn-side-window-to-left ()
  "Move the selected side window to the left side of the frame."
  (interactive)
  (jrdn-window-to-side-window 'left))

(defun jrdn-side-window-to-right ()
  "Move the selected side window to the right side of the frame."
  (interactive)
  (jrdn-window-to-side-window 'right))

(defun jrdn-side-window-to-top ()
  "Move the selected side window to the top of the frame."
  (interactive)
  (jrdn-window-to-side-window 'top))

(defun jrdn-side-window-to-bottom ()
  "Move the selected side window to the bottom of the frame."
  (interactive)
  (jrdn-window-to-side-window 'bottom))

;;;
;;; ROTATE
;;;
(use-package rotate
  :bind (:map jrdn--map ("r" . rotate-layout)))

;;;
;;; MOVE BETWEEN WINDOWS
;;;
(use-package windmove
  :ensure nil
  :config (windmove-default-keybindings))


;;;
;;; WINNER
;;;
(use-package winner
  :ensure nil
  :config (winner-mode 1))
