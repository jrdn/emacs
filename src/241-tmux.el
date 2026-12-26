;;; -*- lexical-binding: t -*-
;;;;;;;;;;;
;;; TMUX ;;;
;;;;;;;;;;;
(require 'transient)

(defun jrdn-tmux--run (&rest args)
  "Run tmux with ARGS; return trimmed stdout, or signal `user-error' on failure."
  (with-temp-buffer
    (let ((status (apply #'call-process "tmux" nil t nil args)))
      (unless (zerop status)
        (user-error "tmux %s: %s" (car args) (string-trim (buffer-string))))
      (string-trim-right (buffer-string)))))

(defun jrdn-tmux--lines (format &rest args)
  "Run tmux ARGS with -F FORMAT and return the output as a list of field lists."
  (condition-case nil
      (mapcar (lambda (l) (split-string l "\t"))
              (split-string (apply #'jrdn-tmux--run
                                   (append args (list "-F" format)))
                            "\n" t))
    (user-error nil)))

(defun jrdn-tmux--read-session (prompt &optional allow-new)
  "Read a tmux session name with PROMPT.  With ALLOW-NEW, accept unknown names."
  (let* ((rows (jrdn-tmux--lines
                "#{session_name}\t#{session_windows}\t#{?session_attached,attached,detached}"
                "list-sessions"))
         (table (mapcar (lambda (r) (cons (nth 0 r) r)) rows)))
    (unless (or rows allow-new) (user-error "No tmux sessions"))
    (completing-read
     prompt
     (lambda (str pred action)
       (if (eq action 'metadata)
           `(metadata
             (annotation-function
              . ,(lambda (c)
                   (when-let* ((r (cdr (assoc c table))))
                     (format "  %s windows, %s" (nth 1 r) (nth 2 r))))))
         (complete-with-action action table str pred)))
     nil (not allow-new))))

(defun jrdn-tmux--read-window (session prompt)
  "Read a window of SESSION with PROMPT; return its target, e.g. \"sess:2\"."
  (let* ((rows (jrdn-tmux--lines
                "#{window_index}\t#{window_name}\t#{?window_active,*,}\t#{pane_current_path}"
                "list-windows" "-t" (concat "=" session)))
         (cands (mapcar (lambda (r)
                          (cons (format "%s: %s%s  %s" (nth 0 r) (nth 1 r)
                                        (nth 2 r) (abbreviate-file-name (or (nth 3 r) "")))
                                (nth 0 r)))
                        rows))
         (choice (completing-read prompt cands nil t)))
    (format "=%s:%s" session (cdr (assoc choice cands)))))

;;;###autoload
(defun jrdn-tmux-attach-window (session target)
  "Attach a terminal buffer to the single window TARGET of SESSION.
Uses a throwaway grouped session with tmux's prefix and status bar
disabled, so keys pass straight through to the program in the window.
The grouped session is destroyed when the buffer's client detaches; the
real windows are untouched."
  (interactive
   (let ((session (jrdn-tmux--read-session "Session: ")))
     (list session (jrdn-tmux--read-window session "Attach window: "))))
  (let* ((index (car (last (split-string target ":"))))
         (group (format "%s-emacs-%04x" session (random #xffff)))
         (group-target (concat "=" group)))
    (jrdn-tmux--run "new-session" "-d" "-t" (concat "=" session) "-s" group)
    (dolist (opt '(("prefix" "None") ("prefix2" "None")
                   ("status" "off")))
      (apply #'jrdn-tmux--run "set-option" "-t" group opt))
    (jrdn-tmux--run "select-window" "-t" (concat group-target ":" index))
    ;; `destroy-unattached' must be set after attaching, or tmux reaps the
    ;; still-detached session immediately.
    (terminal-command
     (format "tmux attach-session -t %s \\; set-option -t %s destroy-unattached on"
             (shell-quote-argument group-target) (shell-quote-argument group))
     (format "tmux: %s:%s" session index))))

;;;###autoload
(defun jrdn-tmux-attach (&optional window)
  "Attach to a tmux session in a terminal buffer, creating it if new.
With prefix arg WINDOW, pick one window and attach to only it, without
tmux's prefix key or status bar (see `jrdn-tmux-attach-window')."
  (interactive "P")
  (let* ((name (jrdn-tmux--read-session "Attach tmux session: " t))
         (exists (zerop (call-process "tmux" nil nil nil "has-session" "-t" (concat "=" name)))))
    (if (and window exists)
        (jrdn-tmux-attach-window name (jrdn-tmux--read-window name "Window: "))
      (terminal-command
       (format "tmux new-session -A -s %s" (shell-quote-argument name))
       (format "tmux: %s" name)))))

;;;###autoload
(defun jrdn-tmux-new-session (name)
  "Create a detached tmux session NAME in `default-directory' and attach."
  (interactive "sNew tmux session name: ")
  (jrdn-tmux--run "new-session" "-d" "-s" name "-c" (expand-file-name default-directory))
  (jrdn-tmux-attach-to name))

(defun jrdn-tmux-attach-to (name)
  "Attach to existing tmux session NAME."
  (terminal-command (format "tmux attach-session -t %s" (shell-quote-argument (concat "=" name)))
                    (format "tmux: %s" name)))

;;;###autoload
(defun jrdn-tmux-select-window (&optional no-attach)
  "Select a window in a tmux session, then attach to the session.
With prefix arg NO-ATTACH, only switch the window (e.g. for a session
already shown in a terminal buffer, which follows the change)."
  (interactive "P")
  (let* ((session (jrdn-tmux--read-session "Session: "))
         (target (jrdn-tmux--read-window session "Switch to window: ")))
    (jrdn-tmux--run "select-window" "-t" target)
    (if no-attach
        (message "tmux: selected %s" target)
      (jrdn-tmux-attach-to session))))

;;;###autoload
(defun jrdn-tmux-rename-session ()
  "Rename a tmux session."
  (interactive)
  (let* ((old (jrdn-tmux--read-session "Rename session: "))
         (new (read-string (format "Rename %s to: " old) old)))
    (jrdn-tmux--run "rename-session" "-t" (concat "=" old) new)
    (message "tmux: %s -> %s" old new)))

;;;###autoload
(defun jrdn-tmux-rename-window ()
  "Rename a window in a tmux session."
  (interactive)
  (let* ((session (jrdn-tmux--read-session "Session: "))
         (target (jrdn-tmux--read-window session "Rename window: "))
         (new (read-string "New window name: ")))
    (jrdn-tmux--run "rename-window" "-t" target new)
    (message "tmux: renamed window %s to %s" target new)))

;;;###autoload
(defun jrdn-tmux-new-window ()
  "Create a window in a tmux session, optionally named."
  (interactive)
  (let* ((session (jrdn-tmux--read-session "Session: "))
         (name (read-string "Window name (optional): ")))
    (apply #'jrdn-tmux--run "new-window" "-t" (concat "=" session ":") "-c"
           (expand-file-name default-directory)
           (unless (string-empty-p name) (list "-n" name)))
    (message "tmux: new window in %s" session)))

;;;###autoload
(defun jrdn-tmux-kill-window ()
  "Kill a window in a tmux session, after confirmation."
  (interactive)
  (let* ((session (jrdn-tmux--read-session "Session: "))
         (target (jrdn-tmux--read-window session "Kill window: ")))
    (when (yes-or-no-p (format "Kill tmux window %s? " target))
      (jrdn-tmux--run "kill-window" "-t" target))))

;;;###autoload
(defun jrdn-tmux-kill-session ()
  "Kill a tmux session, after confirmation."
  (interactive)
  (let ((name (jrdn-tmux--read-session "Kill session: ")))
    (when (yes-or-no-p (format "Kill tmux session %s? " name))
      (jrdn-tmux--run "kill-session" "-t" (concat "=" name)))))

;;;###autoload (autoload 'jrdn-tmux "241-terminal" nil t)
(transient-define-prefix jrdn-tmux ()
  "Manage tmux sessions and windows."
  [["Session"
    ("a" "Attach / create" jrdn-tmux-attach)
    ("W" "Attach single window" jrdn-tmux-attach-window)
    ("n" "New (here)" jrdn-tmux-new-session)
    ("s" "Switch window" jrdn-tmux-select-window)
    ("r" "Rename" jrdn-tmux-rename-session)
    ("K" "Kill" jrdn-tmux-kill-session)]
   ["Window"
    ("w" "New" jrdn-tmux-new-window)
    ("R" "Rename" jrdn-tmux-rename-window)
    ("k" "Kill" jrdn-tmux-kill-window)]])

(keymap-set jrdn--map "T" #'jrdn-tmux)
