;;; -*- lexical-binding: t -*-
(defvar jrdn--selected-theme nil
  "Currently selected theme.")

(defvar jrdn--default-light-theme 'base16-ayu-light
  "Default light theme")

(defvar jrdn--default-dark-theme 'base16-chalk
  "Default dark theme")

(defvar jrdn--default-tui-theme 'wombat
  "Theme to use by default in TUI mode.")

(defun jrdn--load-theme (theme)
  "Load theme THEME."
  (seq-doseq (theme (-non-nil custom-enabled-themes))
    (disable-theme theme))
  (load-theme theme t)
  (message (concat "Selected theme: " (prin1-to-string theme))))

(defun jrdn--random-dark-theme ()
  "Select a random dark theme."
  (interactive)
  (jrdn--load-theme (seq-random-elt jrdn--dark-themes)))

(defun jrdn--random-light-theme ()
  "Select a random light theme."
  (interactive)
  (jrdn--load-theme (seq-random-elt jrdn--light-themes)))

(defun jrdn-random-theme-all ()
  "Choose a random theme out out all available themes."
  (interactive)
  (let ((selected-theme (seq-random-elt (custom-available-themes))))
    (jrdn--load-theme selected-theme)
    (message (concat "THEME: " (prin1-to-string selected-theme)))))

(defun jrdn-random-theme ()
  "Load a random theme from my favorites."
  (interactive)
  (jrdn--load-theme
   (seq-random-elt (seq-union jrdn--light-themes jrdn--dark-themes))))

(defun jrdn-random-dark-theme ()
  "Load a random dark theme from my favorites."
  (interactive)
  (jrdn--load-theme (seq-random-elt jrdn--dark-themes)))

(defun jrdn-random-light-theme ()
  "Load a random light theme from my favorites."
  (interactive)
  (jrdn--load-theme (seq-random-elt jrdn--light-themes)))

(defun jrdn-theme ()
  "Prompt for a theme to load."
  (interactive)
  (call-interactively #'consult-theme)
  (jrdn--load-theme (car custom-enabled-themes)))


;; load theme by default on startup
(cond
 ((and (is-mac) (window-system))
  (if (s-equals?
       "Dark"
       (s-trim
        (shell-command-to-string
         "defaults read -g AppleInterfaceStyle")))
      (jrdn--load-theme jrdn--default-dark-theme)
    (jrdn--load-theme jrdn--default-light-theme)))
 (t
  (if (window-system)
      (jrdn--load-theme jrdn--default-dark-theme)
    (jrdn--load-theme jrdn--default-tui-theme))))
