;;; -*- lexical-binding: t -*-

;;;
;;; FONTS
;;;
(defvar jrdn--font-size 160
  "Default font size")

(defvar jrdn--preferred-fonts
  '("MonaspiceAr Nerd Font Mono"
    "CaskaydiaCove Nerd Font Mono"
    "CaskaydiaCove Nerd Font"
    "JetBrainsMono Nerd Font Mono"
    "FiraCode Nerd Font"
    "FiraMono Nerd Font"
    "UbuntuMono Nerd Font"
    "Noto Mono"
    "Liberation Mono"
    "Hack Nerd Font Mono"
    "Anonymous Pro")
  "fonts to try and use in priority order")

(defun jrdn--detect-font ()
  "Pick the first availalble font from the preferred font list in `jrdn--preferred-fonts'."
  (-first-item
   (-intersection jrdn--preferred-fonts (font-family-list))))

(defun set-font-size (size)
  "Interactively change font SIZE."
  (interactive "NEnter new font height:")
  (setq jrdn--font-size (* 10 size))
  (set-face-attribute 'default nil :height jrdn--font-size))

(defun set-font ()
  "Interatively switch fonts."
  (interactive)
  (jrdn--set-font-family
   (completing-read "Select a font: " (font-family-list))))

(defvar set-font-preview--history nil
  "History for `set-font-preview'.")

(defun set-font-preview ()
  "Interactively switch fonts, previewing each as you move through candidates."
  (interactive)
  (let ((saved-font (face-attribute 'default :family)))
    (consult--read
     (font-family-list)
     :prompt "Select a font: "
     :require-match t
     :category 'font
     :history 'set-font-preview--history
     :default saved-font
     :state (lambda (action cand)
              (pcase action
                ('return (jrdn--set-font-family (or cand saved-font)))
                ((and 'preview (guard cand)) (jrdn--set-font-family cand)))))))

(defun jrdn--set-font-family (font &optional size)
  (let ((frame-width (frame-native-width))
        (frame-height (frame-native-height)))

    (set-face-attribute 'default nil
                        :family font
                        :height (or size jrdn--font-size))
    (set-frame-size nil frame-width frame-height t)))


(jrdn--set-font-family (jrdn--detect-font) jrdn--font-size)
