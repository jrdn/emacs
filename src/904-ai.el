;; -*- lexical-binding: t; -*-


(defun codex ()
  (interactive)
  (terminal-command "codex" "codex"))

(defun claude ()
  (interactive)
  (terminal-command "claude" "claude"))

(defun pi ()
  (interactive)
  (terminal-command "pi" "pi"))

(defun kilo ()
  (interactive)
  (terminal-command "kilo" "kilo"))

(defun jrdn--project-root ()
  "Return the project root, or `default-directory' if not in a project."
  (or (when-let* ((proj (project-current)))
        (project-root proj))
      default-directory))

(defun claude-app (&optional folder)
  "Open project root (or FOLDER) in Claude Code desktop app."
  (interactive)
  (let* ((dir (or folder (jrdn--project-root)))
         (encoded (url-hexify-string dir))
         (url (concat "claude://code/new?folder=" encoded)))
    (browse-url url)))

(defun codex-app (&optional folder)
  "Open project root (or FOLDER) in Codex app."
  (interactive)
  (let* ((dir (or folder (jrdn--project-root)))
         (default-directory dir))
    (shell-command "codex app")))

(use-package gptel)
;; (use-package gptel-agent
;;   :after (gptel))

(use-package gptel-magit
  :after (gptel magit)
  :hook (magit-mode . gptel-magit-install)
  :config
  ;; Reasoning models make gptel call the callback with (reasoning . TEXT)
  ;; conses (and nil on error); upstream assumes a string. Only act on the
  ;; final string response.
  (defun jrdn-gptel-magit--generate (callback)
    "Generate a commit message for the staged diff, calling CALLBACK with it."
    (let ((diff (magit-git-output "diff" "--cached")))
      (gptel-magit--request diff
        :system gptel-magit-commit-prompt
        :context nil
        :callback (lambda (response info)
                    (cond
                     ((stringp response)
                      (funcall callback
                               (gptel-magit--format-commit-message response)))
                     ((null response)
                      (message "gptel-magit: request failed: %s"
                               (plist-get info :status))))))))
  (advice-add 'gptel-magit--generate :override #'jrdn-gptel-magit--generate))

(defun jrdn-ai-code--mcp-http-server-buffer-p (buffer)
  "Return non-nil when BUFFER is an ai-code MCP socket buffer."
  (string-match-p
   "\\`ai-code-mcp-http-server <127\\.0\\.0\\.1:[0-9]+>\\'"
   (buffer-name buffer)))

(defun jrdn-ai-code--kill-leaked-mcp-socket-buffers ()
  "Kill orphaned ai-code MCP socket buffers left behind by upstream."
  (dolist (buffer (buffer-list))
    (when (jrdn-ai-code--mcp-http-server-buffer-p buffer)
      (kill-buffer buffer))))

(defun jrdn-ai-code--cleanup-mcp-http-accept-buffer
    (orig-fn server client message)
  "Kill the original accepted socket buffer after `ai-code' swaps it."
  (let ((original-buffer (process-buffer client)))
    (funcall orig-fn server client message)
    (when (and (buffer-live-p original-buffer)
               (jrdn-ai-code--mcp-http-server-buffer-p
                original-buffer)
               (not (eq original-buffer (process-buffer client))))
      (kill-buffer original-buffer))))

(defconst jrdn-ai-code--session-prefixes
  '((claude-code . "claude")
    (claude-code-el . "claude")
    (claude-code-ide . "claude")
    (github-copilot-cli . "copilot"))
  "Map `ai-code' backends to terminal session buffer prefixes.
Only entries that differ from the backend symbol name are listed;
all others fall back to the symbol name.")

(defun jrdn-ai-code--session-prefix ()
  "Return the session buffer prefix for the active `ai-code' backend."
  (when (fboundp 'ai-code--effective-backend)
    (let ((backend (ai-code--effective-backend)))
      (or (alist-get backend jrdn-ai-code--session-prefixes)
          (symbol-name backend)))))

(defun jrdn-ai-code--session-buffer ()
  "Return the current backend's session buffer for this project, if any."
  (when-let* ((prefix (jrdn-ai-code--session-prefix))
              (working-dir
               (ai-code-backends-infra--session-working-directory))
              (buffers
               (ai-code-backends-infra--find-session-buffers
                prefix working-dir)))
    (or (seq-find
         (lambda (buffer) (get-buffer-window buffer t)) buffers)
        (ai-code-backends-infra--select-session-buffer
         prefix working-dir))))

(defun jrdn-ai-code-toggle-session-window ()
  "Toggle visibility of the active `ai-code' session window."
  (interactive)
  (if-let* ((buffer (jrdn-ai-code--session-buffer))
            (window (get-buffer-window buffer t)))
      (delete-window window)
    (ai-code-cli-switch-to-buffer)))

(use-package ai-code
  :ensure (:host github :repo "tninja/ai-code-interface.el")
  :demand t
  :bind
  ("C-c a" . ai-code-menu)
  (:map jrdn--map ("a" . ai-code-menu))
  :custom
  (ai-code-onboarding-auto-show nil)
  (ai-code-onboarding-seen t)
  :config
  ;; ghostel removed ghostel--window-adjust-process-window-size; shim it with
  ;; the standard Emacs function that ghostel itself now uses internally.
  (unless (fboundp 'ghostel--window-adjust-process-window-size)
    (defalias
      'ghostel--window-adjust-process-window-size
      #'window-adjust-process-window-size-smallest))
  ;; ai-code session linkification can cause frequent property churn in the
  ;; terminal buffer (notably repo path flicker), which slows streaming output.
  (with-eval-after-load 'ai-code-session-link
    (setq ai-code-session-link-enabled nil))
  ;; ai-code leaks accepted network buffers after rebinding the process to a
  ;; hidden client buffer. Clean existing leaks and wrap future accepts.
  (with-eval-after-load 'ai-code-mcp-http-server
    (jrdn-ai-code--kill-leaked-mcp-socket-buffers)
    (unless (advice-member-p
             #'jrdn-ai-code--cleanup-mcp-http-accept-buffer
             'ai-code-mcp-http-server--accept)
      (advice-add
       'ai-code-mcp-http-server--accept
       :around #'jrdn-ai-code--cleanup-mcp-http-accept-buffer)))
  (with-eval-after-load 'ai-code
    (transient-replace-suffix
     'ai-code--menu-ai-cli-session "z"
     '("z"
       "Toggle AI CLI window"
       jrdn-ai-code-toggle-session-window)))
  (setq ai-code-backends-infra-terminal-backend
        (or (bound-and-true-p terminal-command-backend)
            (cond
             ((featurep 'ghostel-module)
              'ghostel)
             ((featurep 'vterm)
              'vterm)
             (t
              'eat))))
  ;; ai-code--activate-effective-backend only fires when effective != selected,
  ;; so the default claude-code backend never gets applied on a fresh session.
  ;; Force-apply it here so start/switch/send fns are wired from the start.
  (ai-code-set-backend ai-code-selected-backend)
  ;; (global-set-key (kbd "C-c a") #'ai-code-menu)
  (ai-code-prompt-filepath-completion-mode 1))

(defvar jrdn--claude-settings-file
  (expand-file-name "emacs-claude-settings.json"
                    temporary-file-directory))

(defun jrdn-sync-claude-theme ()
  "Set ai-code claude switches to pass current Emacs theme to Claude Code."
  (let ((json
         (format "{\"theme\":\"%s\"}"
                 (symbol-name
                  (frame-parameter nil 'background-mode)))))
    (with-temp-file jrdn--claude-settings-file
      (insert json))
    (setq ai-code-claude-code-program-switches
          (list "--settings" jrdn--claude-settings-file))))

(add-hook 'after-load-theme-hook #'jrdn-sync-claude-theme)
(jrdn-sync-claude-theme)
