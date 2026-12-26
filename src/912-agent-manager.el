;;; 912-agent-manager.el --- Attach to agent-manager sessions -*- lexical-binding: t -*-

;;; Commentary:

;; agent-manager runs each session in a tmux session named `am_<id>'.
;; `agent-manager-attach' picks one and attaches to it in a terminal buffer
;; (ghostel/vterm/eat, via `terminal-command').  `agent-manager-tui' opens
;; the interactive manager itself.

;;; Code:

(require 'json)

(defvar agent-manager-state-db
  (expand-file-name "~/Library/Application Support/agent-manager/state.db")
  "Path to agent-manager's SQLite state database.")

(defun agent-manager--sessions ()
  "Return unarchived agent-manager sessions with a live tmux session.
The CLI refuses to run outside an agent-manager pane, so read its state DB
directly (read-only) and ask each session's tmux socket what is alive."
  (let* ((out (with-temp-buffer
                (unless (zerop (call-process
                                "sqlite3" nil t nil "-readonly" "-json"
                                agent-manager-state-db
                                "select id, name, tool, cwd, group_name, status, tmux_socket
                                 from sessions where archived = 0
                                 order by group_name, sort_order"))
                  (user-error "Reading agent-manager state failed: %s" (buffer-string)))
                (buffer-string)))
         (rows (unless (string-empty-p out)
                 (json-parse-string out :object-type 'plist :array-type 'list)))
         (live (make-hash-table :test 'equal)))
    (dolist (sock (delete-dups (mapcar (lambda (r) (plist-get r :tmux_socket)) rows)))
      (with-temp-buffer
        (when (zerop (call-process "tmux" nil '(t nil) nil "-S" sock
                                   "list-sessions" "-F" "#S"))
          (dolist (name (split-string (buffer-string) "\n" t))
            (puthash (cons sock name) t live)))))
    (seq-filter (lambda (r)
                  (gethash (cons (plist-get r :tmux_socket)
                                 (concat "am_" (plist-get r :id)))
                           live))
                rows)))

(defun agent-manager--candidate (s)
  "Return a (LABEL . SESSION) completion pair for S."
  (cons (format "%s  [%s/%s, %s]  %s"
                (plist-get s :name) (plist-get s :tool) (plist-get s :status)
                (or (plist-get s :group_name) "-")
                (abbreviate-file-name (plist-get s :cwd)))
        s))

;;;###autoload
(defun agent-manager-attach ()
  "Attach to an agent-manager session in a terminal buffer."
  (interactive)
  (let* ((cands (mapcar #'agent-manager--candidate (agent-manager--sessions)))
         (_ (unless cands (user-error "No running agent-manager sessions")))
         (choice (completing-read "Agent session: " cands nil t))
         (s (cdr (assoc choice cands))))
    (terminal-command (format "tmux -S %s attach-session -t am_%s"
                              (shell-quote-argument (plist-get s :tmux_socket))
                              (plist-get s :id))
                      (format "am: %s" (plist-get s :name)))))

;;;###autoload
(defun agent-manager-tui ()
  "Open the interactive agent-manager in a terminal buffer."
  (interactive)
  (terminal-command "agent-manager" "agent-manager"))

(keymap-set jrdn--map "m" #'agent-manager-attach)
(keymap-set jrdn--map "M" #'agent-manager-tui)

(provide '912-agent-manager)
;;; 912-agent-manager.el ends here
