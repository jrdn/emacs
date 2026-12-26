;;; -*- lexical-binding: t -*-

(defun insert-current-date ()
  "Insert the current date in YYYY-MM-DD format at point."
  (interactive)
  (insert (format-time-string "%Y-%m-%d")))

(defun insert-current-datetime ()
  "Insert the current date and time in YYYY-MM-DD HH:MM format at point."
  (interactive)
  (insert (format-time-string "%Y-%m-%d %H:%M")))

;;;
;;; OBSIDIAN
;;;
(use-package obsidian
  ;; `obsidian-directory' has a :set function that also refreshes
  ;; `obsidian--relative-path-length'; plain setq bypasses it.
  :init (make-directory jrdn-notes-directory t)
  :custom (obsidian-directory jrdn-notes-directory)
  :config (global-obsidian-mode 1))

;;;
;;; MISC
;;;
(defun jrdn--comment-box (msg i)
  (let* ((commentChar (string-to-char comment-start))
         (width (+ 2 (length msg) (* 2 i)))
         (side (make-string i commentChar))
         (line (make-string width commentChar)))

    (insert (concat line "\n"))
    (insert (concat side " " msg " " side "\n"))
    (insert (concat line "\n"))))

(defun comment-box (msg)
  (interactive "sMessage: ")
  (jrdn--comment-box msg 3))

(defun comment-box-2 (msg)
  (interactive "sMessage: ")
  (jrdn--comment-box msg 2))

(defun comment-box-3 (msg)
  (interactive "sMessage: ")
  (jrdn--comment-box msg 3))

(defun comment-box-4 (msg)
  (interactive "sMessage: ")
  (jrdn--comment-box msg 4))

(defun comment-box-5 (msg)
  (interactive "sMessage: ")
  (jrdn--comment-box msg 5))


;;;
;;; SPACE-TREE
;;;
;; (use-package space-tree
;;   :ensure (:host github :repo "chiply/space-tree")
;;   :config
;;   (space-tree-init))


;;;
;;; AI-CODE
;;;
(defun ai-code-start-in-dir (dir)
  "Start an ai-code session rooted at DIR instead of the project root."
  (interactive (list
                (read-directory-name "Start AI session in: "
                                     default-directory)))
  (cl-letf (((symbol-function
              'ai-code-backends-infra--session-working-directory)
             (lambda () (expand-file-name dir))))
    (call-interactively #'ai-code-cli-start)))


(defvar jrdn--side-window-zoom-config nil
  "Saved window configuration from before the last side-window zoom.")

(defun jrdn-toggle-zoom-side-window ()
  "Toggle zooming the current side window to fill the frame.
Saves the window configuration before zooming; restores it on the next call."
  (interactive)
  (if jrdn--side-window-zoom-config
      (progn
        (set-window-configuration jrdn--side-window-zoom-config)
        (setq jrdn--side-window-zoom-config nil))
    (setq jrdn--side-window-zoom-config
          (current-window-configuration))
    (let ((buf (current-buffer)))
      (delete-window)
      (switch-to-buffer buf)
      (delete-other-windows))))


;;;
;;; MISE
;;;
(defun jrdn--mise-tasks ()
  "Return the list of mise tasks in the current workspace.
Each element is an alist parsed from `mise task -l -J'."
  (with-temp-buffer
    (call-process "mise" nil t nil "task" "-l" "-J")
    (goto-char (point-min))
    (json-parse-buffer :object-type 'alist :array-type 'list)))

(defun mise-run ()
  "Select a mise task and run it with `compile'."
  (interactive)
  (let* ((tasks (jrdn--mise-tasks))
         (candidates
          (mapcar
           (lambda (task)
             (let ((name (alist-get 'name task))
                   (desc (alist-get 'description task)))
               (cons
                (if (and desc (not (string-empty-p desc)))
                    (format "%s  —  %s" name desc)
                  name)
                name)))
           tasks))
         (choice (completing-read "Mise task: " candidates nil t))
         (name (cdr (assoc choice candidates))))
    (let ((compilation-buffer-name-function
           (lambda (_mode) (format "*mise %s*" name))))
      (compile (format "mise run %s" (shell-quote-argument name))))))

;;; ELFEED
(use-package elfeed
  :commands (elfeed)
  :custom
  (elfeed-db-directory "~/.cache/elfeed")
  (elfeed-search-filter "@2-weeks-ago +unread")
  :config
  ;; Background sync every 20 minutes, started once elfeed is first used.
  (run-at-time "20 min" (* 20 60) #'elfeed-update-background))

(defvar jrdn-newsblur-user nil
  "NewsBlur username. Set in ~/.config/private.el.")

(defvar jrdn-newsblur-password nil
  "NewsBlur password. Set in ~/.config/private.el.")

(use-package elfeed-protocol
  :after elfeed
  :custom
  (elfeed-use-curl t)
  (elfeed-protocol-enabled-protocols '(newsblur))
  ;; NewsBlur login needs curl to keep a session cookie. elfeed runs curl
  ;; without a shell, so the path must be expanded here: a literal "~" makes
  ;; curl silently skip the cookie jar and every request looks logged out.
  (elfeed-curl-extra-arguments
   (let ((jar (expand-file-name "~/.cache/elfeed/newsblur-cookie")))
     (list "-c" jar "-b" jar)))
  :config
  ;; Evaluated when elfeed loads, i.e. after private.el has set the vars.
  (setq elfeed-feeds
        `((,(format "newsblur+https://%s@newsblur.com"
                    jrdn-newsblur-user)
           :password ,jrdn-newsblur-password)))
  (elfeed-protocol-enable))

(defun jrdn-elfeed-show-eww ()
  "Open the current elfeed entry's link in eww."
  (interactive)
  (eww (elfeed-entry-link elfeed-show-entry)))

(with-eval-after-load 'elfeed-show
  (define-key elfeed-show-mode-map "w" #'jrdn-elfeed-show-eww))

(use-package elfeed-summary
  :after elfeed
  :commands (jrdn-elfeed-summary)
  :config
  (defun jrdn-elfeed-summary ()
    "Open `elfeed-summary' with one unread search per NewsBlur folder."
    (interactive)
    (let ((folders
           (cl-loop
            for
            host
            being
            the
            hash-keys
            of
            elfeed-protocol-newsblur-categories
            using
            (hash-values cats)
            append
            (cl-loop
             for
             item
             across
             cats
             for
             pair
             =
             (car-safe item)
             when
             (consp pair)
             collect
             (symbol-name (car pair))))))
      (setq
       elfeed-summary-settings
       `((group
          (:title . "All")
          (:elements
           (search (:filter . "+unread") (:title . "All unread"))))
         (group
          (:title . "Folders")
          (:elements
           ,@
           (mapcar
            (lambda (f)
              `(search
                (:filter . ,(format "+%s +unread" f)) (:title . ,f)))
            ;; elfeed filters split on spaces, so skip those names
            (seq-remove
             (lambda (f) (string-match-p " " f)) folders)))))))
    (elfeed-summary)))


(use-package rexel
  :vc (:url "https://github.com/dakra/rexel" :lisp-dir "lisp")
  ;; Session and block commands from any buffer
  :bind-keymap ("C-c C-r" . rexel-prefix-map)
  :custom
  ;; The macOS app doesn't put `rex' on PATH, and rexel only looks for
  ;; the "Rex Beta" app's copy on its own
  (rexel-program
   (or
    (executable-find "rex")
    "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"))
  ;; Show a session's focused block instead of asking what to show
  (rexel-attach-display 'focused)
  ;; In a project, M-x rexel uses the project's session
  (rexel-default-session-function #'rexel-project-session-label))
