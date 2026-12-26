;;; -*- lexical-binding: t -*-
;;;;;;;;;;;;;;;
;;; GHOSTTY ;;;
;;;;;;;;;;;;;;;
(use-package ghostel
  :ensure (:host github :repo "dakra/ghostel")
  :custom
  ;; Send C-\ to the terminal (agent-manager uses it) instead of Emacs'
  ;; `toggle-input-method'.
  (ghostel-keymap-exceptions '("C-c" "C-x" "C-u" "C-h" "M-x" "M-:"))
  :config
  (defun ghostel-named (name)
    (interactive)
    (let ((ghostel-buffer-name (concat "*ghostel - " name "*")))
      (ghostel)))

  (defun jrdn-ghostel-force-resize ()
    "Force ghostel to resync its terminal size with the current window."
    (interactive)
    (when-let* ((window (get-buffer-window (current-buffer) t)))
      (ghostel--adjust-size window t)))

  (define-key ghostel-mode-map (kbd "C-c r") #'jrdn-ghostel-force-resize))

;;;;;;;;;;;;;
;;; VTERM ;;;
;;;;;;;;;;;;;
(when (is-linuxish)
  ;; Declare special so the `let' bindings below are dynamic under lexical-binding.
  (defvar multi-vterm-buffer-name)
  (defvar vterm-shell)
  (use-package vterm
    :custom
    (vterm-clear-scrollback-when-clearing t)
    (vterm-max-scrollback 100000)
    (vterm-shell shell-file-name)

    :config
    (defun vterm-named (name)
      (interactive "sName: ")
      (let ((multi-vterm-buffer-name "vterm"))
        (multi-vterm)
        (multi-vterm-rename-buffer name)))

    (defun vterm-command (command &optional name)
      (interactive "sCommand: ")
      (let ((bufname
             (if name
                 name
               (-first-item (s-split-words command))))
            (multi-vterm-buffer-name "vterm")
            (vterm-shell command))
        (multi-vterm)
        (multi-vterm-rename-buffer bufname))))

  (use-package multi-vterm
    :after vterm)

  (use-package vterm-editor
    :after vterm
    :bind (:map vterm-mode-map ("C-c e" . vterm-editor-open)))

  (defun jrdn-vterm-refresh ()
    "Force vterm display to refresh by triggering a resize event (sends SIGWINCH)."
    (interactive)
    (when-let* ((window (get-buffer-window (current-buffer) t)))
      (with-selected-window window
        (ignore-errors
          (enlarge-window 1)
          (shrink-window 1)))))

  (with-eval-after-load 'vterm
    (define-key vterm-mode-map (kbd "C-c r") #'jrdn-vterm-refresh)))

;;;
;;; TERMINAL DISPATCH
;;;
(defvar terminal-command-backend nil
  "Force a specific backend for `terminal-command'.
One of `ghostel', `vterm', `eat', or nil (auto-detect).")

(defun ghostel-command (command &optional name)
  (let* ((bufname (or name (-first-item (s-split-words command))))
         (buf (generate-new-buffer (format "*ghostel: %s*" bufname))))
    (ghostel-exec buf shell-file-name (list "-c" command))
    (pop-to-buffer buf)))

(defun terminal-command (command &optional name)
  "Run COMMAND in a terminal: ghostel (native module) > vterm > eat.
Set `terminal-command-backend' to override auto-detection."
  (let ((bufname (or name (-first-item (s-split-words command)))))
    (pcase (or terminal-command-backend
               (cond
                ((featurep 'ghostel-module)
                 'ghostel)
                ((featurep 'vterm)
                 'vterm)
                (t
                 'eat)))
      ('ghostel (ghostel-command command bufname))
      ('vterm (vterm-command command bufname))
      (_
       (let ((buf (generate-new-buffer (format "*eat: %s*" bufname))))
         (with-current-buffer buf
           (eat-mode)
           (eat-exec
            buf bufname shell-file-name nil (list "-c" command)))
         (pop-to-buffer buf))))))


(jrdn-elpaca-wait "terminal config")

;;;;;;;;;;;;;;;;;;;;;;;
;;; Terminal Keymap ;;;
;;;;;;;;;;;;;;;;;;;;;;;
(defun jrdn--ghostel-new ()
  (interactive)
  (with-prefix-arg '(4) (call-interactively #'ghostel)))

(cond
 ((featurep 'ghostel-module)
  (keymap-set jrdn--map (kbd "[") #'ghostel-previous)
  (keymap-set jrdn--map (kbd "]") #'ghostel-next)
  (keymap-set jrdn--map (kbd "}") #'jrdn--ghostel-new))
 ((featurep 'vterm)
  (keymap-set jrdn--map (kbd "[") #'multi-vterm-prev)
  (keymap-set jrdn--map (kbd "]") #'multi-vterm-next)
  (keymap-set jrdn--map (kbd "}") #'multi-vterm)))

(jrdn-elpaca-wait "terminal keybindings")
