;; ;;; 905-ai-pi.el --- pi backend for ai-code -*- lexical-binding: t; -*-

;; ;; pi backend for ai-code-interface.
;; ;; Provides start/switch/send/resume functions and registers the backend.
;; ;; Integrates with ai-code MCP agent to expose Emacs tools to pi.

;; (with-eval-after-load 'ai-code-backends
;;   (require 'ai-code-backends)
;;   (require 'ai-code-backends-infra)
;;   (require 'ai-code-mcp-agent)

;;   (defcustom ai-code-pi-program "pi"
;;     "Path to the pi CLI executable."
;;     :type 'string
;;     :group 'ai-code)

;;   (defcustom ai-code-pi-program-switches nil
;;     "Command line switches to pass to pi on startup."
;;     :type '(repeat string)
;;     :group 'ai-code)

;;   (defconst ai-code-pi--session-prefix "pi"
;;     "Session prefix for pi buffer names.")

;;   (defvar ai-code-pi--processes (make-hash-table :test 'equal)
;;     "Hash table mapping pi session keys to processes.")

;;   (defun ai-code-mcp-agent--pi-config-file (url)
;;     "Write a pi MCP config file for URL and return its path.
;; pi-mcp-adapter reads standard MCP config format."
;;     (let ((config-file
;;            (make-temp-file "ai-code-mcp-pi-" nil ".json")))
;;       (with-temp-file config-file
;;         (insert
;;          (json-encode
;;           `((mcpServers
;;              .
;;              ((,ai-code-mcp-agent--server-name
;;                .
;;                ((type . "http") (url . ,url)))))))))
;;       config-file))

;;   (defun jrdn-ai-code-mcp-agent--inject-command-pi
;;       (orig-fn backend command url)
;;     "Handle pi backend MCP injection.
;; Advice around `ai-code-mcp-agent--inject-command' to add pi support."
;;     (if (eq backend 'pi)
;;         (let ((config-file (ai-code-mcp-agent--pi-config-file url)))
;;           (concat
;;            command
;;            " --mcp-config "
;;            (shell-quote-argument config-file)))
;;       (funcall orig-fn backend command url)))

;;   (unless (advice-member-p
;;            #'jrdn-ai-code-mcp-agent--inject-command-pi
;;            'ai-code-mcp-agent--inject-command)
;;     (advice-add
;;      'ai-code-mcp-agent--inject-command
;;      :around #'jrdn-ai-code-mcp-agent--inject-command-pi))

;;   (add-to-list 'ai-code-mcp-agent-enabled-backends 'pi)

;;   ;;;###autoload
;;   (defun ai-code-pi (&optional arg)
;;     "Start pi using `ai-code-backends-infra' logic.
;; With prefix ARG, prompt for CLI args.
;; Integrates with ai-code MCP agent to expose Emacs tools."
;;     (interactive "P")
;;     (ai-code-backends-infra--start-cli-session
;;      (list
;;       :program ai-code-pi-program
;;       :switches ai-code-pi-program-switches
;;       :label "pi"
;;       :process-table ai-code-pi--processes
;;       :session-prefix ai-code-pi--session-prefix
;;       :escape-function #'ai-code-backends-infra--terminal-send-escape
;;       :env-vars '("TERM_PROGRAM=emacs")
;;       :prepare-launch
;;       (lambda (working-dir command)
;;         (let* ((mcp-launch
;;                 (ai-code-mcp-agent-prepare-launch
;;                  'pi working-dir command))
;;                (mcp-post-start-fn
;;                 (plist-get mcp-launch :post-start-fn)))
;;           (list
;;            :command (plist-get mcp-launch :command)
;;            :cleanup-fn (plist-get mcp-launch :cleanup-fn)
;;            :post-start-fn
;;            (lambda (buffer process instance-name)
;;              (when mcp-post-start-fn
;;                (funcall mcp-post-start-fn
;;                         buffer
;;                         process
;;                         instance-name)))))))
;;      arg))

;;   ;;;###autoload
;;   (defun ai-code-pi-switch-to-buffer (&optional force-prompt)
;;     "Switch to the pi CLI buffer.
;; When FORCE-PROMPT is non-nil, prompt to select a session."
;;     (interactive "P")
;;     (ai-code-backends-infra--cli-switch-to-buffer
;;      "pi" ai-code-pi--session-prefix force-prompt))

;;   ;;;###autoload
;;   (defun ai-code-pi-send-command (line)
;;     "Send LINE to pi CLI."
;;     (interactive "spi> ")
;;     (ai-code-backends-infra--cli-send-command
;;      "pi" ai-code-pi--session-prefix line))

;;   ;;;###autoload
;;   (defun ai-code-pi-resume (&optional arg)
;;     "Resume a previous pi CLI session.
;; With prefix ARG, prompt for additional CLI args."
;;     (interactive "P")
;;     (let ((ai-code-pi-program-switches
;;            (append ai-code-pi-program-switches '("--resume"))))
;;       (ai-code-pi arg)))

;;   (add-to-list
;;    'ai-code-backends
;;    '(pi
;;      :label "pi"
;;      :require nil
;;      :start ai-code-pi
;;      :switch ai-code-pi-switch-to-buffer
;;      :send ai-code-pi-send-command
;;      :resume ai-code-pi-resume
;;      :config nil
;;      :agent-file "AGENTS.md"
;;      :upgrade "npm install -g @earendil-works/pi-coding-agent@latest"
;;      :install-skills nil
;;      :cli "pi")))

;; (provide '905-ai-pi)
;; ;;; 905-ai-pi.el ends here
