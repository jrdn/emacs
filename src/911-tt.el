;;; 911-tt.el --- Emacs client for tt task manager -*- lexical-binding: t -*-

;; Package-Requires: ((emacs "28.1") (magit-section "3.0") (transient "0.4.0"))

;;; Commentary:

;; Magit-style interface for the tt CLI task manager.
;; Entry point: `tt-status'.  Wire a key yourself:
;;
;;   (global-set-key (kbd "C-c t") #'tt-status)

;;; Code:

(require 'cl-lib)
(require 'eieio)
(require 'project)
(require 'seq)

;; magit-section/transient are deps of magit (declared in 250-git.el).
;; elpaca autoloads provide the feature without defining classes — force-load if needed.
(unless (cl-find-class 'magit-section)
  (if (locate-library "magit-section")
      (load "magit-section" nil t)
    (let ((f (or load-file-name buffer-file-name)))
      (add-hook 'after-init-hook (lambda () (load f nil t)) t))
    (signal
     (quote jrdn-config-deferred)
     (list "deferred: magit-section not yet installed"))))
(unless (fboundp 'transient-define-prefix)
  (load "transient" nil t))

(declare-function markdown-mode "markdown-mode")

;;;; Customization

(defgroup tt nil
  "Emacs client for tt task manager."
  :group 'tools
  :prefix "tt-")

(defcustom tt-executable "tt"
  "Path to the tt executable."
  :type 'string
  :group 'tt)

;;;; Faces

(defface tt-priority-critical '((t :inherit error))
  "P0."
  :group 'tt)
(defface tt-priority-high '((t :inherit warning))
  "P1."
  :group 'tt)
(defface tt-priority-medium '((t :inherit success))
  "P2."
  :group 'tt)
(defface tt-priority-low '((t :inherit shadow))
  "P3/P4."
  :group 'tt)

(defface tt-task-id '((t :inherit font-lock-constant-face))
  "Face for task IDs."
  :group 'tt)

(defface tt-header-in-progress
  '((((class color) (background dark))
     :weight bold
     :extend t
     :foreground "#ffd27f"
     :background "#3b2a12"
     :box (:line-width (1 . -1) :color "#7a5625"))
    (((class color) (background light))
     :weight bold
     :extend t
     :foreground "#7c4a03"
     :background "#fff3cd"
     :box (:line-width (1 . -1) :color "#d8b45b"))
    (t :inherit warning :weight bold))
  "In Progress section heading."
  :group 'tt)

(defface tt-header-open
  '((((class color) (background dark))
     :weight bold
     :extend t
     :foreground "#9fc5ff"
     :background "#14263d"
     :box (:line-width (1 . -1) :color "#315b87"))
    (((class color) (background light))
     :weight bold
     :extend t
     :foreground "#0b5394"
     :background "#dbeafe"
     :box (:line-width (1 . -1) :color "#7da7d9"))
    (t :inherit magit-section-heading :weight bold))
  "Open section heading."
  :group 'tt)

(defface tt-header-ready '((t :inherit tt-header-open))
  "Ready section heading."
  :group 'tt)

(defface tt-header-review '((t :inherit tt-header-in-progress))
  "In Review section heading."
  :group 'tt)

(defface tt-header-backlog '((t :inherit tt-header-done))
  "Backlog section heading."
  :group 'tt)

(defface tt-header-blocked
  '((((class color) (background dark))
     :weight bold
     :extend t
     :foreground "#ff9f9f"
     :background "#3d1818"
     :box (:line-width (1 . -1) :color "#8a3a3a"))
    (((class color) (background light))
     :weight bold
     :extend t
     :foreground "#8a1c1c"
     :background "#fde2e2"
     :box (:line-width (1 . -1) :color "#d98a8a"))
    (t :inherit error :weight bold))
  "Blocked section heading."
  :group 'tt)

(defface tt-button
  '((t :inherit shadow :box (:line-width (1 . -1))))
  "Header buttons."
  :group 'tt)

(defface tt-button-active
  '((t :inherit tt-button :weight bold :foreground "white" :background "#3b5b8a"))
  "The selected header button."
  :group 'tt)

(defface tt-header-project
  '((t :inherit magit-section-heading :weight bold :extend t :height 1.1))
  "Project heading in the dashboard."
  :group 'tt)

(defface tt-header-done
  '((((class color) (background dark))
     :weight bold
     :extend t
     :foreground "#b8c0cc"
     :background "#232830"
     :box (:line-width (1 . -1) :color "#4c566a"))
    (((class color) (background light))
     :weight bold
     :extend t
     :foreground "#495057"
     :background "#e9ecef"
     :box (:line-width (1 . -1) :color "#adb5bd"))
    (t :inherit shadow :weight bold))
  "Done/Cancelled section heading."
  :group 'tt)

;;;; Project root

(defun tt--project-root ()
  "Return the current project root, or `default-directory'."
  (or (when-let* ((proj (project-current)))
        (project-root proj))
      default-directory))

;;;; Subprocess wrapper

(defun tt--parse-json (raw)
  "Parse RAW JSON string; return nil for null/empty, signal on error."
  (let ((trimmed (string-trim raw)))
    (if (or (string-empty-p trimmed) (equal trimmed "null"))
        nil
      (condition-case err
          (json-parse-string trimmed
                             :object-type 'alist
                             :array-type 'list
                             :null-object nil
                             :false-object nil)
        (json-parse-error
         (user-error "tt: JSON parse error: %s\nRaw: %s"
                     (error-message-string err)
                     raw))))))

(defun tt--call (args callback &optional error-callback)
  "Invoke tt with ARGS asynchronously; --json is appended automatically.
On success, CALLBACK receives the parsed result.
On failure, ERROR-CALLBACK is called with an error string (or `user-error' signals)."
  (let* ((default-directory (tt--project-root))
         (cmd (append (list tt-executable) args (list "--json")))
         (buf (generate-new-buffer " *tt-output*")))
    (make-process
     :name "tt"
     :buffer buf
     :command cmd
     :noquery t
     :filter
     (lambda (proc string)
       (when (buffer-live-p (process-buffer proc))
         (with-current-buffer (process-buffer proc)
           (goto-char (point-max))
           (insert string))))
     :sentinel
     (lambda (proc _event)
       (when (memq (process-status proc) '(exit signal))
         (let* ((exit-code (process-exit-status proc))
                (raw
                 (with-current-buffer (process-buffer proc)
                   (string-trim (buffer-string)))))
           (kill-buffer (process-buffer proc))
           (if (zerop exit-code)
               (condition-case err
                   (funcall callback (tt--parse-json raw))
                 (user-error
                  (if error-callback
                      (funcall error-callback
                               (error-message-string err))
                    (signal 'user-error (cdr err)))))
             (if error-callback
                 (funcall error-callback
                          (format "tt: command failed (exit %d): %s"
                                  exit-code
                                  raw))
               (user-error "tt: command failed (exit %d): %s"
                           exit-code
                           raw))))))
     :connection-type 'pipe)))

(defun tt--call-sync (args)
  "Invoke tt with ARGS synchronously; --json is appended automatically."
  (let* ((default-directory (tt--project-root))
         (cmd (append (list tt-executable) args (list "--json")))
         raw
         exit-code)
    (with-temp-buffer
      (setq exit-code
            (apply #'call-process (car cmd) nil t nil (cdr cmd)))
      (setq raw (string-trim (buffer-string))))
    (if (zerop exit-code)
        (or (tt--parse-json raw) '())
      (user-error "tt: command failed: %s" raw))))

;;;; Query helpers

(defun tt-list (on-done &optional _include-done)
  "Fetch tasks asynchronously, calling ON-DONE with a list of task alists.
Always fetches all statuses; display filtering is handled on the Emacs side."
  (tt--call
   '("ls" "--all")
   (lambda (result) (funcall on-done (or result '())))))

(defun tt-show (id callback &optional error-callback)
  "Fetch task ID asynchronously; CALLBACK receives the full show result alist."
  (tt--call (list "show" id) callback error-callback))

;;;; Task accessors

(defun tt-task-field (task field)
  (alist-get field task))
(defun tt-task-id (task)
  (tt-task-field task 'id))
(defun tt-task-title (task)
  (tt-task-field task 'title))
(defun tt-task-status (task)
  (tt-task-field task 'status))
(defun tt-task-priority (task)
  (tt-task-field task 'priority))
(defun tt-task-assignee (task)
  (tt-task-field task 'assignee))
(defun tt-task-description (task)
  (tt-task-field task 'description))
(defun tt-task-comment-count (task)
  (tt-task-field task 'comment_count))
(defun tt-task-subtask-count (task)
  (tt-task-field task 'subtask_count))

(defun tt-priority-face (priority)
  (pcase priority
    (0 'tt-priority-critical)
    (1 'tt-priority-high)
    (2 'tt-priority-medium)
    (_ 'tt-priority-low)))

(defun tt-priority-label (priority)
  (pcase priority
    (0 "P0")
    (1 "P1")
    (2 "P2")
    (3 "P3")
    (4 "P4")
    (_ "P?")))

(defun tt-priority-name (priority)
  (pcase priority
    (0 "Critical")
    (1 "High")
    (2 "Medium")
    (3 "Low")
    (4 "Backlog")
    (_ "Unknown")))

;;;; Section classes

(defclass
 tt-group-section
 (magit-section)
 ((keymap :initform 'tt-group-section-map))
 "Section class for task-group headings.")

(defclass
 tt-task-section
 (magit-section)
 ((keymap :initform 'tt-task-section-map))
 "Section class for a single task.  The `value' slot holds the task alist.")

;;;; Keymaps

(defvar-keymap tt-task-section-map
  :doc
  "Keymap active when point is on a task line."
  "<mouse-1>"
  #'tt-visit-task-at-mouse
  "RET"
  #'tt-visit-task-at-point)

(defvar-keymap tt-group-section-map
  :doc "Keymap active when point is on a group heading.")

(defvar-keymap tt-graph-entry-map
  :doc
  "Keymap active on graph task entries."
  "<mouse-1>"
  #'tt-visit-task-at-mouse
  "RET"
  #'tt-visit-task-at-point)

(defvar-keymap tt-status-mode-map
  :doc "Keymap for `tt-status-mode'."
  :parent
  magit-section-mode-map
  "a"
  #'tt-toggle-include-done
  "g"
  #'tt-status-refresh
  "v"
  #'tt-graph
  "D"
  #'tt-dashboard
  "q"
  #'quit-window
  "?"
  #'tt-dispatch
  "c"
  #'tt-create-dispatch
  "C"
  #'tt-claim-task-at-point
  "S"
  #'tt-edit-status-at-point
  "x"
  #'tt-done-task-at-point
  "e"
  #'tt-edit-dispatch
  "m"
  #'tt-add-comment-at-point
  "M"
  #'tt-add-comment-multiline-at-point
  "r"
  #'tt-relate-at-point
  "y"
  #'tt-copy-id-at-point
  "RET"
  #'tt-visit-task-at-point)

(define-derived-mode
 tt-status-mode
 magit-section-mode
 "TT"
 "Major mode for the tt task manager status buffer."
 :group
 'tt
 (setq-local revert-buffer-function #'tt-status-refresh))

(defvar-keymap tt-graph-mode-map
  :doc
  "Keymap for `tt-graph-mode'."
  "a"
  #'tt-toggle-include-done
  "g"
  #'tt-graph-refresh
  "v"
  #'tt-graph
  "s"
  #'tt-status
  "q"
  #'quit-window
  "?"
  #'tt-dispatch
  "c"
  #'tt-create-dispatch
  "C"
  #'tt-claim-task-at-point
  "S"
  #'tt-edit-status-at-point
  "x"
  #'tt-done-task-at-point
  "e"
  #'tt-edit-dispatch
  "m"
  #'tt-add-comment-at-point
  "M"
  #'tt-add-comment-multiline-at-point
  "r"
  #'tt-relate-at-point
  "y"
  #'tt-copy-id-at-point
  "RET"
  #'tt-visit-task-at-point)

(define-derived-mode
 tt-graph-mode
 special-mode
 "TT Graph"
 "Major mode for the tt task graph buffer."
 :group
 'tt
 (setq-local revert-buffer-function #'tt-graph-refresh))

(defun tt--configure-keymaps ()
  "Apply mutable bindings and parent relationships to tt keymaps.
Called at load time and safe to call again after live-session reloads."
  (dolist (binding
           '(("<mouse-1>" . tt-visit-task-at-mouse)
             ("RET" . tt-visit-task-at-point)
             ("a" . tt-toggle-include-done)
             ("g" . tt-status-refresh)
             ("q" . quit-window)
             ("?" . tt-dispatch)
             ("c" . tt-create-dispatch)
             ("C" . tt-claim-task-at-point)
             ("S" . tt-edit-status-at-point)
             ("x" . tt-done-task-at-point)
             ("e" . tt-edit-dispatch)
             ("m" . tt-add-comment-at-point)
             ("M" . tt-add-comment-multiline-at-point)
             ("r" . tt-relate-at-point)
             ("y" . tt-copy-id-at-point)))
    (keymap-set tt-task-section-map (car binding) (cdr binding)))
  (dolist (binding
           '(("a" . tt-toggle-include-done)
             ("g" . tt-status-refresh)
             ("q" . quit-window)
             ("?" . tt-dispatch)
             ("c" . tt-create-dispatch)
             ("C" . tt-claim-task-at-point)
             ("S" . tt-edit-status-at-point)
             ("x" . tt-done-task-at-point)
             ("e" . tt-edit-dispatch)
             ("m" . tt-add-comment-at-point)
             ("M" . tt-add-comment-multiline-at-point)
             ("r" . tt-relate-at-point)
             ("y" . tt-copy-id-at-point)
             ("RET" . tt-visit-task-at-point)))
    (keymap-set tt-group-section-map (car binding) (cdr binding)))
  (dolist (binding
           '(("a" . tt-toggle-include-done)
             ("g" . tt-status-refresh)
             ("v" . tt-graph)
             ("D" . tt-dashboard)
             ("q" . quit-window)
             ("?" . tt-dispatch)
             ("c" . tt-create-dispatch)
             ("C" . tt-claim-task-at-point)
             ("S" . tt-edit-status-at-point)
             ("x" . tt-done-task-at-point)
             ("e" . tt-edit-dispatch)
             ("m" . tt-add-comment-at-point)
             ("M" . tt-add-comment-multiline-at-point)
             ("r" . tt-relate-at-point)
             ("y" . tt-copy-id-at-point)
             ("RET" . tt-visit-task-at-point)))
    (keymap-set tt-status-mode-map (car binding) (cdr binding)))
  (dolist (binding
           '(("<mouse-1>" . tt-visit-task-at-mouse)
             ("RET" . tt-visit-task-at-point)
             ("a" . tt-toggle-include-done)
             ("g" . tt-graph-refresh)
             ("v" . tt-graph)
             ("s" . tt-status)
             ("q" . quit-window)
             ("?" . tt-dispatch)
             ("c" . tt-create-dispatch)
             ("C" . tt-claim-task-at-point)
             ("S" . tt-edit-status-at-point)
             ("x" . tt-done-task-at-point)
             ("e" . tt-edit-dispatch)
             ("m" . tt-add-comment-at-point)
             ("M" . tt-add-comment-multiline-at-point)
             ("r" . tt-relate-at-point)
             ("y" . tt-copy-id-at-point)))
    (keymap-set tt-graph-entry-map (car binding) (cdr binding)))
  (dolist (binding
           '(("a" . tt-toggle-include-done)
             ("g" . tt-graph-refresh)
             ("v" . tt-graph)
             ("s" . tt-status)
             ("q" . quit-window)
             ("?" . tt-dispatch)
             ("c" . tt-create-dispatch)
             ("C" . tt-claim-task-at-point)
             ("S" . tt-edit-status-at-point)
             ("x" . tt-done-task-at-point)
             ("e" . tt-edit-dispatch)
             ("m" . tt-add-comment-at-point)
             ("M" . tt-add-comment-multiline-at-point)
             ("r" . tt-relate-at-point)
             ("y" . tt-copy-id-at-point)
             ("RET" . tt-visit-task-at-point)))
    (keymap-set tt-graph-mode-map (car binding) (cdr binding)))
  (set-keymap-parent tt-task-section-map tt-status-mode-map)
  (set-keymap-parent tt-group-section-map tt-status-mode-map)
  (set-keymap-parent tt-graph-entry-map tt-graph-mode-map))

(tt--configure-keymaps)

;;;; Rendering helpers

(defconst tt--status-icons
  '(("open" . "○")
    ("backlog" . "·")
    ("ready" . "◇")
    ("in_progress" . "◐")
    ("blocked" . "⊘")
    ("in_review" . "◑")
    ("done" . "✓")
    ("cancelled" . "✗"))
  "Alist mapping tt status strings to display icons.")

(defconst tt--active-status-order
  '("ready" "in_progress" "blocked" "in_review" "open" "backlog")
  "Preferred display order for active tt statuses.")

(defconst tt--done-statuses '("done" "cancelled")
  "tt statuses hidden by default.")

(defun tt--done-status-p (status)
  "Return non-nil when STATUS is hidden until done/cancelled is toggled on."
  (member status tt--done-statuses))

(defun tt--visible-tasks (tasks include-done)
  "Return TASKS visible under INCLUDE-DONE.
Backlog remains visible by default; only done/cancelled tasks are hidden until
the toggle is enabled."
  (if include-done
      tasks
    (seq-filter
     (lambda (task)
       (not (tt--done-status-p (tt-task-status task))))
     tasks)))

(defun tt--status-icon (status)
  (or (alist-get status tt--status-icons nil nil #'equal) "?"))

(defun tt--status-label (status)
  "Return a display label for STATUS."
  (capitalize
   (replace-regexp-in-string "_" " " (or status "unknown"))))

(defun tt--tasks-with-status (tasks status)
  "Return sorted TASKS whose status equals STATUS."
  (tt--sort-tasks
   (seq-filter
    (lambda (task) (equal status (tt-task-status task))) tasks)))

(defun tt--uncategorized-active-statuses (tasks)
  "Return active statuses in TASKS that do not have fixed sections."
  (sort (delete-dups
         (seq-filter
          (lambda (status)
            (not
             (or (member status tt--active-status-order)
                 (member status tt--done-statuses))))
          (mapcar #'tt-task-status tasks)))
        (lambda (a b) (string-lessp (or a "") (or b "")))))

(defconst tt--overview-id-width 8)
(defconst tt--overview-priority-width 4)
(defconst tt--overview-title-min-width 20)
(defconst tt--overview-title-fallback-width 12)
(defconst tt--overview-assignee-max-width 18)

(defun tt--buffer-width (buf)
  (or (when-let* ((win (get-buffer-window buf t)))
        (window-width win))
      (frame-width) 80))

(defun tt--max-string-width (strings)
  (apply #'max
         0
         (mapcar (lambda (s) (string-width (or s ""))) strings)))

(defun tt--fit-column (text width)
  (if (<= width 0)
      ""
    (truncate-string-to-width (or text "") width 0 ?\s)))

(defun tt--propertize-priority-label (priority &optional width)
  (let ((face (tt-priority-face priority))
        (label (tt-priority-label priority)))
    (propertize (if width
                    (format (format "%%-%ds" width) label)
                  label)
                'face face 'font-lock-face face)))

(defun tt--format-group-heading (label face count)
  (let* ((width (max 1 (1- (tt--buffer-width (current-buffer)))))
         (heading
          (tt--fit-column (format " %s (%d) " label count) width)))
    (propertize heading 'face face 'font-lock-face face)))

(defun tt--count-suffix-text (task)
  "Return a compact comment/subtask count suffix for TASK."
  (let ((comment-count (or (tt-task-comment-count task) 0))
        (subtask-count (or (tt-task-subtask-count task) 0))
        parts)
    (when (> comment-count 0)
      (push (format "c:%d" comment-count) parts))
    (when (> subtask-count 0)
      (push (format "t:%d" subtask-count) parts))
    (string-join (nreverse parts) " ")))

(defun tt--task-display-id (task)
  "Return the ID to show for TASK; the dashboard shows it without project."
  (or (tt-task-field task 'display_id) (tt-task-id task)))

(defun tt--compute-overview-layout (buf tasks &optional with-project)
  "Compute column widths for the status overview from TASKS.
When WITH-PROJECT is non-nil, reserve a project column."
  (let* ((id-width
          (max tt--overview-id-width
               (1+ (tt--max-string-width
                    (mapcar #'tt--task-display-id tasks)))))
         (assignee-width
          (min tt--overview-assignee-max-width
               (tt--max-string-width
                (mapcar
                 (lambda (task) (or (tt-task-assignee task) ""))
                 tasks))))
         (suffix-width
          (tt--max-string-width
           (mapcar #'tt--count-suffix-text tasks)))
         (suffix-overhead
          (if (> suffix-width 0)
              (+ 2 suffix-width)
            0))
         (title-content-width
          (tt--max-string-width
           (mapcar
            (lambda (task) (or (tt-task-title task) "")) tasks)))
         (project-width
          (if with-project
              (tt--max-string-width
               (mapcar (lambda (task) (alist-get 'project task)) tasks))
            0))
         ;; id + gap(2) + priority + gap(2) [+ project + gap(2)]
         (base-width (+ 4 id-width tt--overview-priority-width
                        (if (> project-width 0) (+ 2 project-width) 0)))
         (window-width (tt--buffer-width buf))
         (available
          (- window-width base-width assignee-width suffix-overhead))
         (title-width
          (min available
               (max tt--overview-title-min-width
                    title-content-width))))
    (when (< title-width tt--overview-title-fallback-width)
      (setq title-width tt--overview-title-fallback-width))
    `((id . ,id-width)
      (project . ,project-width)
      (title . ,title-width)
      (assignee . ,assignee-width)
      (suffix . ,suffix-width))))

(defun tt--format-task-line (task layout)
  "Return a formatted list of strings for TASK using column LAYOUT."
  (let* ((id (tt--task-display-id task))
         (project-width (alist-get 'project layout 0))
         (title (or (tt-task-title task) ""))
         (priority (tt-task-priority task))
         (assignee (or (tt-task-assignee task) ""))
         (suffix (tt--count-suffix-text task))
         (id-width (alist-get 'id layout))
         (title-width (alist-get 'title layout))
         (assignee-width (alist-get 'assignee layout))
         (suffix-width (alist-get 'suffix layout 0)))
    (list
     (propertize (tt--fit-column id (max 0 (1- id-width)))
                 'face
                 'tt-task-id)
     " "
     (tt--propertize-priority-label priority
                                    tt--overview-priority-width)
     "  "
     (when (> project-width 0)
       (propertize (concat (tt--fit-column (alist-get 'project task)
                                           project-width)
                           "  ")
                   'face 'shadow))
     (propertize (tt--fit-column title title-width) 'face 'default)
     (when (> assignee-width 0)
       (propertize (concat
                    "  " (tt--fit-column assignee assignee-width))
                   'face 'shadow))
     (when (and (> suffix-width 0) (not (string-empty-p suffix)))
       (propertize (format "  %s" suffix) 'face 'shadow)))))

(defun tt--insert-task-line (task layout)
  "Insert TASK as a leaf section at point using LAYOUT."
  (let ((line (tt--format-task-line task layout)))
    (magit-insert-section
     (tt-task-section task)
     (magit-insert-heading (apply #'concat (delq nil line))))))

(defun tt--insert-group (label face tasks layout)
  "Insert a collapsible section for LABEL/FACE with TASKS; skip when empty."
  (when tasks
    (magit-insert-section
     (tt-group-section label)
     (magit-insert-heading
      (tt--format-group-heading label face (length tasks)))
     (dolist (task tasks)
       (tt--insert-task-line task layout))
     (insert "\n"))))

(defun tt--sort-tasks (tasks)
  "Sort TASKS by priority then id."
  (sort (copy-sequence tasks)
        (lambda (a b)
          (let ((pa (or (tt-task-priority a) 99))
                (pb (or (tt-task-priority b) 99))
                (ia (or (tt-task-id a) ""))
                (ib (or (tt-task-id b) "")))
            (if (= pa pb)
                (string-lessp ia ib)
              (< pa pb))))))

;;;; Graph view

(defun tt--graph-build (tasks)
  "Return graph metadata derived from TASKS.
Result is a plist with `:roots', `:children', and `:index'.
Hierarchy is inferred from the `parent_id' field of each task."
  (let ((index (make-hash-table :test 'equal))
        (children (make-hash-table :test 'equal))
        (incoming (make-hash-table :test 'equal)))
    (dolist (task tasks)
      (let ((id (tt-task-id task)))
        (puthash id task index)
        (puthash id 0 incoming)))
    (dolist (task tasks)
      (let ((parent-id (tt-task-field task 'parent_id)))
        (when (and parent-id (gethash parent-id index))
          (puthash
           (tt-task-id task)
           (1+ (gethash (tt-task-id task) incoming 0))
           incoming)
          (push task (gethash parent-id children)))))
    (list
     :roots
     (tt--sort-tasks
      (seq-filter
       (lambda (task)
         (zerop (gethash (tt-task-id task) incoming 0)))
       tasks))
     :children children
     :index index)))

(defun tt--insert-graph-node-line (prefix task marker)
  "Insert one graph line for TASK with PREFIX and status MARKER."
  (let ((start (point)))
    (insert prefix)
    (insert (propertize marker 'face 'shadow))
    (insert " ")
    (insert (propertize (or (tt-task-id task) "") 'face 'tt-task-id))
    (insert " ")
    (insert (tt--propertize-priority-label (tt-task-priority task)))
    (insert "  ")
    (insert (or (tt-task-title task) ""))
    (insert "\n")
    (add-text-properties
     start (1- (point))
     `(tt-task
       ,task
       keymap
       ,tt-graph-entry-map
       follow-link
       t
       mouse-face
       highlight
       help-echo
       "RET: visit task"))))

(defun tt--insert-graph-subtree (task graph prefix is-last seen stack)
  "Insert TASK and its children from GRAPH.
PREFIX is nil for root nodes and a string for nested nodes — this
distinguishes roots (no connector) from depth-1 children (connector
drawn against an empty parent prefix).  IS-LAST controls ├─/└─ choice.
SEEN tracks globally emitted IDs; STACK tracks the current path for
cycle detection."
  (let* ((id (tt-task-id task))
         (at-root (null prefix))
         (eff-prefix (or prefix ""))
         (connector
          (if at-root
              ""
            (concat
             eff-prefix
             (if is-last
                 "└─"
               "├─"))))
         (child-prefix
          (if at-root
              ""
            (concat
             eff-prefix
             (if is-last
                 "   "
               "│  "))))
         (children
          (tt--sort-tasks
           (or (gethash id (plist-get graph :children)) '())))
         (seen-before (gethash id seen))
         (cycle (member id stack)))
    (tt--insert-graph-node-line
     connector task
     (if (or seen-before cycle)
         "↺"
       (tt--status-icon (tt-task-status task))))
    (unless (or seen-before cycle)
      (puthash id t seen)
      (let ((count (length children))
            (index 0))
        (dolist (child children)
          (setq index (1+ index))
          (tt--insert-graph-subtree
           child
           graph
           child-prefix
           (= index count)
           seen
           (cons id stack)))))))

(defun tt--render-graph (buf tasks)
  "Render parent-child task graph for TASKS into BUF."
  (when (buffer-live-p buf)
    (let* ((include-done (buffer-local-value 'tt--include-done buf))
           (shown (tt--visible-tasks tasks include-done))
           (graph (tt--graph-build shown))
           (seen (make-hash-table :test 'equal))
           (roots (plist-get graph :roots)))
      (with-current-buffer buf
        (let ((inhibit-read-only t))
          (erase-buffer)
          (insert (propertize "TT Task Graph" 'face 'bold))
          (when-let* ((root tt--buffer-root))
            (insert
             (propertize (format "  %s" (abbreviate-file-name root))
                         'face 'shadow)))
          (when-let* ((label (tt--include-done-label)))
            (insert label))
          (insert "\n")
          (insert
           (propertize "Parent-child hierarchy.\n\n" 'face 'shadow))
          (if (null shown)
              (insert
               (propertize "  No tasks found.\n" 'face 'shadow))
            (dolist (root roots)
              (tt--insert-graph-subtree root graph nil t seen nil))
            (let ((remaining
                   (seq-filter
                    (lambda (task)
                      (not (gethash (tt-task-id task) seen)))
                    (tt--sort-tasks shown))))
              (when remaining
                (insert "\n")
                (insert
                 (propertize "Remaining\n"
                             'face
                             '(bold magit-section-heading)))
                (dolist (task remaining)
                  (tt--insert-graph-subtree
                   task graph nil t seen nil)))))
          (tt--restore-refresh-state))))))

;;;; Status buffer state and rendering

(defvar-local tt--buffer-root nil
  "Project root directory for this tt buffer.")

(defvar-local tt--include-done nil
  "Whether this buffer includes done/cancelled tasks.")

(defvar-local tt--refresh-state nil
  "Saved cursor state for restoring position after an async refresh.")

(defun tt--clamp-position (pos)
  (max (point-min) (min (or pos (point-min)) (point-max))))

(defun tt--capture-refresh-state ()
  (let ((win (get-buffer-window (current-buffer) 0)))
    (setq tt--refresh-state
          (list
           :point
           (if (window-live-p win)
               (window-point win)
             (point))
           :window-start
           (when (window-live-p win)
             (window-start win))))))

(defun tt--restore-refresh-state ()
  (let* ((state tt--refresh-state)
         (point-pos (tt--clamp-position (plist-get state :point)))
         (window-start (plist-get state :window-start)))
    (setq tt--refresh-state nil)
    (goto-char point-pos)
    (dolist (win (get-buffer-window-list (current-buffer) nil t))
      (set-window-point win point-pos)
      (when window-start
        (set-window-start win (tt--clamp-position window-start) t)))))

(defun tt--header-button (label action &optional active)
  "Return LABEL as a clickable button running ACTION in the current buffer.
ACTIVE highlights it as the current choice."
  (let ((buf (current-buffer)))
    (make-text-button
     (concat "[" label "]") nil
     'action (lambda (_) (with-current-buffer buf (funcall action)))
     'face (if active 'tt-button-active 'tt-button)
     'follow-link t
     'help-echo "RET or mouse-1: switch")))

(defun tt--include-done-label ()
  "Return a button that toggles showing done/cancelled tasks."
  (concat "  "
          (tt--header-button
           (if tt--include-done
               "including done/cancelled"
             "hiding done/cancelled")
           #'tt-toggle-include-done)))

(defun tt--render-status (buf tasks)
  "Render TASKS into the status buffer BUF, partitioned by status."
  (when (buffer-live-p buf)
    (let* ((include-done (buffer-local-value 'tt--include-done buf))
           (shown (tt--visible-tasks tasks include-done))
           (ready (tt--tasks-with-status shown "ready"))
           (in-progress (tt--tasks-with-status shown "in_progress"))
           (blocked (tt--tasks-with-status shown "blocked"))
           (in-review (tt--tasks-with-status shown "in_review"))
           (open (tt--tasks-with-status shown "open"))
           (backlog (tt--tasks-with-status shown "backlog"))
           (other-statuses (tt--uncategorized-active-statuses shown))
           (done
            (when include-done
              (tt--sort-tasks
               (seq-filter
                (lambda (task)
                  (tt--done-status-p (tt-task-status task)))
                shown))))
           (layout (tt--compute-overview-layout buf shown)))
      (with-current-buffer buf
        (let ((inhibit-read-only t))
          (erase-buffer)
          (magit-insert-section
           (magit-section)
           (insert (propertize "TT" 'face 'bold))
           (when-let* ((root tt--buffer-root))
             (insert
              (propertize (format "  %s" (abbreviate-file-name root))
                          'face 'shadow)))
           (when-let* ((label (tt--include-done-label)))
             (insert label))
           (insert "\n\n")
           (tt--insert-group "Ready" 'tt-header-ready ready layout)
           (tt--insert-group
            "In Progress" 'tt-header-in-progress in-progress layout)
           (tt--insert-group "Blocked" 'tt-header-blocked blocked layout)
           (tt--insert-group
            "In Review" 'tt-header-review in-review layout)
           (tt--insert-group "Open" 'tt-header-open open layout)
           (dolist (status other-statuses)
             (tt--insert-group
              (tt--status-label status)
              'tt-header-open
              (tt--tasks-with-status shown status)
              layout))
           (tt--insert-group
            "Backlog" 'tt-header-backlog backlog layout)
           (tt--insert-group
            "Done / Cancelled" 'tt-header-done done layout)
           (when (and (null ready)
                      (null in-progress)
                      (null blocked)
                      (null in-review)
                      (null open)
                      (null backlog)
                      (null other-statuses)
                      (null done))
             (insert
              (propertize "  No tasks found.\n" 'face 'shadow))))
          (tt--restore-refresh-state))))))

(defun tt--with-counts (task comment-count subtask-count)
  "Return TASK with exact COMMENT-COUNT and SUBTASK-COUNT fields."
  (let ((task (copy-sequence task)))
    (setq task (assq-delete-all 'comment_count task))
    (setq task (assq-delete-all 'subtask_count task))
    (cons
     (cons 'comment_count comment-count)
     (cons (cons 'subtask_count subtask-count) task))))

(defun tt--enrich-with-counts (tasks on-done)
  "Fetch comment/subtask counts for TASKS, call ON-DONE with enriched list."
  (if (null tasks)
      (funcall on-done tasks)
    (let ((comment-counts (make-hash-table :test 'equal))
          (subtask-counts (make-hash-table :test 'equal))
          (pending (list (length tasks))))
      (dolist (task tasks)
        (let ((id (tt-task-id task)))
          (tt--call (list "show" id)
                    (lambda (result)
                      (when result
                        (puthash
                         id
                         (length
                          (or (alist-get 'comments result) '()))
                         comment-counts)
                        (puthash
                         id
                         (length
                          (or (alist-get 'subtasks result) '()))
                         subtask-counts))
                      (setcar pending (1- (car pending)))
                      (when (zerop (car pending))
                        (funcall on-done
                                 (mapcar
                                  (lambda (task)
                                    (let ((id (tt-task-id task)))
                                      (tt--with-counts
                                       task
                                       (gethash id comment-counts 0)
                                       (gethash id subtask-counts
                                                0))))
                                  tasks))))
                    (lambda (_)
                      (setcar pending (1- (car pending)))
                      (when (zerop (car pending))
                        (funcall on-done
                                 (mapcar
                                  (lambda (task)
                                    (let ((id (tt-task-id task)))
                                      (tt--with-counts
                                       task
                                       (gethash id comment-counts 0)
                                       (gethash id subtask-counts
                                                0))))
                                  tasks))))))))))

(defun tt--load-and-render (buf)
  "Fetch tasks and render BUF."
  (let ((root (buffer-local-value 'tt--buffer-root buf))
        (include-done (buffer-local-value 'tt--include-done buf)))
    (let ((default-directory (or root default-directory)))
      (tt-list (lambda (tasks)
                 (tt--enrich-with-counts
                  tasks
                  (lambda (enriched)
                    (tt--render-status buf enriched))))
               include-done))))

;;;; Entry points

(defun tt-status-refresh (&optional _ignore-auto _noconfirm)
  "Refresh the current tt status buffer."
  (interactive)
  (when (buffer-live-p (current-buffer))
    (tt--capture-refresh-state)
    (let ((inhibit-read-only t))
      (erase-buffer)
      (insert (propertize "Loading…\n" 'face 'shadow)))
    (if (derived-mode-p 'tt-dashboard-mode)
        (tt--load-dashboard (current-buffer))
      (tt--load-and-render (current-buffer)))))

(defun tt-toggle-include-done ()
  "Toggle whether the status buffer includes done/cancelled tasks."
  (interactive)
  (unless (or (derived-mode-p 'tt-status-mode)
              (derived-mode-p 'tt-graph-mode))
    (user-error "Only available in tt-status-mode or tt-graph-mode"))
  (setq tt--include-done (not tt--include-done))
  (message "tt: %s done/cancelled tasks"
           (if tt--include-done
               "showing"
             "hiding"))
  (tt--refresh-current-buffer))

;;;###autoload
(defun tt-status ()
  "Open the tt task manager status buffer for the current project."
  (interactive)
  (let* ((root (tt--project-root))
         (buf-name
          (format "*tt: %s*"
                  (file-name-nondirectory
                   (directory-file-name root))))
         (buf (get-buffer-create buf-name)))
    (with-current-buffer buf
      (unless (derived-mode-p 'tt-status-mode)
        (tt-status-mode))
      (setq tt--buffer-root root)
      (tt-status-refresh))
    (pop-to-buffer buf)))

;;;; Dashboard (all projects)

(defvar-local tt--dashboard-group-by 'project
  "How the dashboard groups tasks: `project' or `status'.")

(define-derived-mode
 tt-dashboard-mode
 tt-status-mode
 "TT Dashboard"
 "Major mode for the cross-project tt dashboard.")

(defconst tt--dashboard-groups
  '(("ready" "Ready" tt-header-ready)
    ("in_progress" "In Progress" tt-header-in-progress)
    ("blocked" "Blocked" tt-header-blocked)
    ("in_review" "In Review" tt-header-review)
    ("open" "Open" tt-header-open)
    ("backlog" "Backlog" tt-header-backlog))
  "Fixed dashboard groups: (STATUS LABEL FACE), in display order.")

(defun tt--dashboard-tasks (entries)
  "Flatten global-overview ENTRIES into task alists.
Each task's `id' becomes the qualified project.id so every action
resolves it against the right project; `project' is added."
  (mapcar
   (lambda (entry)
     (let ((task (copy-alist (alist-get 'task entry))))
       (setf (alist-get 'display_id task) (alist-get 'id task))
       (setf (alist-get 'id task) (alist-get 'id entry))
       (setf (alist-get 'project task) (alist-get 'project entry))
       task))
   entries))

(defun tt--insert-dashboard-project (project tasks layout include-done)
  "Insert a section for PROJECT holding TASKS grouped by status."
  (magit-insert-section
   (tt-group-section project)
   (magit-insert-heading
    (tt--format-group-heading project 'tt-header-project (length tasks)))
   (dolist (group tt--dashboard-groups)
     (tt--insert-group
      (nth 1 group) (nth 2 group)
      (tt--tasks-with-status tasks (car group)) layout))
   (dolist (status (tt--uncategorized-active-statuses tasks))
     (tt--insert-group
      (tt--status-label status) 'tt-header-open
      (tt--tasks-with-status tasks status) layout))
   (when include-done
     (tt--insert-group
      "Done / Cancelled" 'tt-header-done
      (tt--sort-tasks
       (seq-filter (lambda (task) (tt--done-status-p (tt-task-status task)))
                   tasks))
      layout))
   (insert "\n")))

(defun tt--insert-dashboard-by-status (tasks layout include-done)
  "Insert TASKS from all projects grouped by status, projects as a column."
  (dolist (group tt--dashboard-groups)
    (tt--insert-group
     (nth 1 group) (nth 2 group)
     (tt--tasks-with-status tasks (car group)) layout))
  (dolist (status (tt--uncategorized-active-statuses tasks))
    (tt--insert-group
     (tt--status-label status) 'tt-header-open
     (tt--tasks-with-status tasks status) layout))
  (when include-done
    (tt--insert-group
     "Done / Cancelled" 'tt-header-done
     (tt--sort-tasks
      (seq-filter (lambda (task) (tt--done-status-p (tt-task-status task)))
                  tasks))
     layout)))

(defun tt-dashboard-set-grouping (group-by)
  "Group the dashboard by GROUP-BY, `project' or `status'."
  (unless (derived-mode-p 'tt-dashboard-mode)
    (user-error "Only available in the tt dashboard"))
  (unless (eq group-by tt--dashboard-group-by)
    (setq tt--dashboard-group-by group-by)
    (tt-status-refresh)))

(defun tt-dashboard-toggle-grouping ()
  "Switch the dashboard between grouping by project and by status."
  (interactive)
  (unless (derived-mode-p 'tt-dashboard-mode)
    (user-error "Only available in the tt dashboard"))
  (setq tt--dashboard-group-by
        (if (eq tt--dashboard-group-by 'project) 'status 'project))
  (message "tt: grouping by %s" tt--dashboard-group-by)
  (tt-status-refresh))

(defun tt--render-dashboard (buf tasks)
  "Render TASKS from all projects into the dashboard BUF."
  (when (buffer-live-p buf)
    (let* ((include-done (buffer-local-value 'tt--include-done buf))
           (group-by (buffer-local-value 'tt--dashboard-group-by buf))
           (shown (tt--visible-tasks tasks include-done))
           (layout (tt--compute-overview-layout
                    buf shown (eq group-by 'status)))
           (by-project
            (sort (seq-group-by (lambda (task) (alist-get 'project task))
                                shown)
                  (lambda (a b) (string-lessp (car a) (car b))))))
      (with-current-buffer buf
        (let ((inhibit-read-only t))
          (erase-buffer)
          (magit-insert-section
           (magit-section)
           (insert (propertize "TT Dashboard" 'face 'bold))
           (insert (tt--include-done-label))
           (insert "  ")
           (dolist (mode '(project status))
             (insert (tt--header-button
                      (format "by %s" mode)
                      (lambda () (tt-dashboard-set-grouping mode))
                      (eq mode group-by))
                     " "))
           (insert "\n\n")
           (cond
            ((null shown)
             (insert (propertize "  No tasks found.\n" 'face 'shadow)))
            ((eq group-by 'status)
             (tt--insert-dashboard-by-status shown layout include-done))
            (t
             (pcase-dolist (`(,project . ,project-tasks) by-project)
               (tt--insert-dashboard-project
                project project-tasks layout include-done)))))
          (tt--restore-refresh-state))))))

(defun tt--load-dashboard (buf)
  "Fetch tasks from every project and render the dashboard in BUF."
  (let ((default-directory
         (or (buffer-local-value 'tt--buffer-root buf) default-directory)))
    (tt--call
     '("global-overview" "--all")
     (lambda (entries)
       (tt--render-dashboard buf (tt--dashboard-tasks entries)))
     (lambda (msg)
       (when (buffer-live-p buf)
         (with-current-buffer buf
           (let ((inhibit-read-only t))
             (erase-buffer)
             (insert (propertize msg 'face 'error)))))))))

;; Bound on the status map: the section keymaps inherit from it, not from
;; the dashboard map.
(keymap-set tt-status-mode-map "G" #'tt-dashboard-toggle-grouping)

;;;###autoload
(defun tt-dashboard ()
  "Open a dashboard of tasks across all projects."
  (interactive)
  (let ((root (tt--project-root))
        (buf (get-buffer-create "*tt: dashboard*")))
    (with-current-buffer buf
      (unless (derived-mode-p 'tt-dashboard-mode)
        (tt-dashboard-mode))
      (setq tt--buffer-root root)
      (tt-status-refresh))
    (pop-to-buffer buf)))

(defun tt-graph-refresh (&optional _ignore-auto _noconfirm)
  "Refresh the current tt graph buffer."
  (interactive)
  (when (buffer-live-p (current-buffer))
    (tt--capture-refresh-state)
    (let ((inhibit-read-only t))
      (erase-buffer)
      (insert (propertize "Loading graph…\n" 'face 'shadow)))
    (let ((buf (current-buffer))
          (root tt--buffer-root)
          (include-done tt--include-done))
      (let ((default-directory (or root default-directory)))
        (tt-list (lambda (tasks) (tt--render-graph buf tasks))
                 include-done)))))

;;;###autoload
(defun tt-graph ()
  "Open the tt task graph buffer for the current project."
  (interactive)
  (let* ((root (tt--project-root))
         (buf-name
          (format "*tt-graph: %s*"
                  (file-name-nondirectory
                   (directory-file-name root))))
         (buf (get-buffer-create buf-name)))
    (with-current-buffer buf
      (unless (derived-mode-p 'tt-graph-mode)
        (tt-graph-mode))
      (setq tt--buffer-root root)
      (tt-graph-refresh))
    (pop-to-buffer buf)))

;;;; Task context helpers

(defun tt--task-at-point ()
  "Return the task alist at point, or nil."
  (cond
   ((derived-mode-p 'tt-status-mode)
    (when-let* ((section (magit-current-section))
                ((cl-typep section 'tt-task-section)))
      (oref section value)))
   ((derived-mode-p 'tt-graph-mode)
    (or (get-text-property (point) 'tt-task)
        (get-text-property (line-beginning-position) 'tt-task)))
   ((derived-mode-p 'tt-task-mode)
    tt--current-task)
   (t
    nil)))

(defun tt--require-task-at-point ()
  (or (tt--task-at-point) (user-error "No task at point")))

(defun tt--refresh-current-buffer ()
  (cond
   ((derived-mode-p 'tt-status-mode)
    (tt-status-refresh))
   ((derived-mode-p 'tt-graph-mode)
    (tt-graph-refresh))
   ((derived-mode-p 'tt-task-mode)
    (tt-task-refresh))))

;;;; Visit task

;;;###autoload
(defun tt-visit-task-at-point ()
  "Open the detail buffer for the task at point."
  (interactive)
  (let ((id (tt-task-id (tt--require-task-at-point))))
    (if (derived-mode-p 'tt-status-mode)
        (tt-show-task-split id)
      (tt-show-task id))))

;;;###autoload
(defun tt-visit-task-at-mouse (event)
  "Open the task at mouse EVENT."
  (interactive "e")
  (mouse-set-point event)
  (tt-visit-task-at-point))

;;;; Task detail view

(defvar-keymap tt-task-mode-map
  :doc
  "Keymap for `tt-task-mode'."
  "q"
  #'quit-window
  "g"
  #'tt-task-refresh
  "?"
  #'tt-dispatch
  "c"
  #'tt-create-dispatch
  "C"
  #'tt-claim-task-at-point
  "S"
  #'tt-edit-status-at-point
  "x"
  #'tt-done-task-at-point
  "e"
  #'tt-edit-dispatch
  "m"
  #'tt-add-comment-at-point
  "M"
  #'tt-add-comment-multiline-at-point
  "r"
  #'tt-relate-at-point
  "y"
  #'tt-copy-id-at-point)

(define-derived-mode
 tt-task-mode
 special-mode
 "TT Task"
 "Major mode for displaying a single tt task."
 :group
 'tt
 (setq-local revert-buffer-function #'tt-task-refresh)
 (visual-line-mode 1))

(defvar-local tt--task-id nil
  "ID of the task shown in this buffer.")
(defvar-local tt--current-task nil
  "Current task alist in this buffer.")

(defun tt--normalize-text (value)
  "Normalize block VALUE for display in the task detail buffer."
  (when (stringp value)
    (let ((text
           (string-replace
            "\r\n" "\n" (string-replace "\r" "\n" value))))
      (when (and (not (string-match-p "\n" text))
                 (string-match-p "\\\\[nrt]" text))
        (setq text
              (replace-regexp-in-string
               "\\\\n" "\n"
               (replace-regexp-in-string
                "\\\\t"
                "\t"
                (replace-regexp-in-string "\\\\r" "\n" text t t)
                t
                t)
               t t)))
      text)))

(defun tt--fontify-basic-markdown-region (beg end)
  "Apply fallback markdown-style faces between BEG and END."
  (save-excursion
    (goto-char beg)
    (let ((in-code-block nil))
      (while (< (point) end)
        (let ((line-beg (line-beginning-position))
              (line-end (line-end-position)))
          (cond
           ((looking-at "[[:space:]]*\\(?:```\\|~~~\\)")
            (setq in-code-block (not in-code-block))
            (add-text-properties
             line-beg line-end
             '(face shadow font-lock-face shadow)))
           (in-code-block
            (add-text-properties
             line-beg line-end
             '(face fixed-pitch font-lock-face fixed-pitch)))
           ((looking-at "[[:space:]]*\\(#+\\)\\s-+\\(.+\\)")
            (add-text-properties
             (match-beginning 1)
             (match-end 1)
             '(face shadow font-lock-face shadow))
            (add-text-properties
             (match-beginning 2) (match-end 2)
             '(face
               (bold magit-section-heading)
               font-lock-face
               (bold magit-section-heading))))
           ((looking-at
             "[[:space:]]*\\([-+*]\\|[0-9]+\\.\\)\\s-+\\(\\[[ xX]\\]\\s-+\\)?")
            (add-text-properties
             line-beg (match-end 0)
             '(face shadow font-lock-face shadow)))
           ((looking-at "[[:space:]]*>")
            (add-text-properties
             line-beg line-end
             '(face shadow font-lock-face shadow))))
          (goto-char (min end (1+ line-end))))))
    (goto-char beg)
    (while (re-search-forward "`[^`\n]+`" end t)
      (add-text-properties
       (match-beginning 0) (match-end 0)
       '(face
         font-lock-constant-face
         font-lock-face
         font-lock-constant-face)))))

(defun tt--fontified-markdown-string (text)
  "Return TEXT with markdown-mode font-lock properties when available."
  (when (or (fboundp 'markdown-mode) (require 'markdown-mode nil t))
    (with-temp-buffer
      (insert text)
      (markdown-mode)
      (font-lock-ensure (point-min) (point-max))
      (buffer-substring (point-min) (point-max)))))

(defun tt--insert-rich-block (value &optional indent)
  "Insert VALUE as a lightly formatted markdown block.
When INDENT is non-nil, indent each inserted line by that many columns."
  (let ((text (tt--normalize-text value)))
    (when (and text (not (string-empty-p (string-trim text))))
      (let* ((formatted
              (with-temp-buffer
                (insert text)
                (unless (string-suffix-p "\n" text)
                  (insert "\n"))
                (buffer-string)))
             (fontified
              (or (tt--fontified-markdown-string formatted)
                  (with-temp-buffer
                    (insert formatted)
                    (tt--fontify-basic-markdown-region
                     (point-min) (point-max))
                    (buffer-string))))
             (indented
              (if indent
                  (with-temp-buffer
                    (insert fontified)
                    (indent-rigidly (point-min) (point-max) indent)
                    (buffer-string))
                fontified)))
        (insert indented)))))

(defun tt--render-field (label value &optional face)
  "Insert a single-line metadata row LABEL: VALUE."
  (when value
    (insert
     (propertize (format "%-14s" (concat label ":")) 'face 'shadow))
    (insert (propertize (format "%s" value) 'face (or face 'default)))
    (insert "\n")))

(defvar-keymap tt-task-id-link-map
  :doc
  "Keymap for linked task IDs in the detail view."
  "<mouse-1>"
  #'tt--open-task-id-link-at-mouse
  "RET"
  #'tt--open-task-id-link-at-point)

(defun tt--task-id-link-props (id)
  "Return text properties for a linked task ID."
  (list
   'face
   'tt-task-id
   'tt-task-id
   id
   'keymap
   tt-task-id-link-map
   'help-echo
   "RET or mouse-1: open subtask"))

(defun tt--open-task-id-link-at-point ()
  "Open the task ID at point in a new detail window."
  (interactive)
  (let ((id
         (or (get-text-property (point) 'tt-task-id)
             (get-text-property
              (max (point-min) (1- (point))) 'tt-task-id))))
    (unless (and id (not (string-empty-p id)))
      (user-error "No task ID at point"))
    (tt-show-task-split id)))

(defun tt--open-task-id-link-at-mouse (event)
  "Open the task ID under mouse EVENT in a new detail window."
  (interactive "e")
  (mouse-set-point event)
  (tt--open-task-id-link-at-point))

(defun tt--render-long-field (label value)
  "Insert a block field with LABEL heading and multi-line VALUE."
  (when-let* ((text (tt--normalize-text value)))
    (when (not (string-empty-p (string-trim text)))
      (insert
       (propertize (concat label "\n")
                   'face
                   '(bold magit-section-heading)))
      (tt--insert-rich-block text)
      (insert "\n"))))

(defun tt--render-subtasks (subtasks)
  "Insert a Subtasks section for SUBTASKS list."
  (when subtasks
    (insert
     (propertize "Subtasks\n" 'face '(bold magit-section-heading)))
    (dolist (sub subtasks)
      (insert "  ")
      (insert
       (propertize (tt--status-icon (alist-get 'status sub))
                   'face
                   'shadow))
      (insert "  ")
      (insert
       (apply #'propertize
              (format "%-8s" (or (alist-get 'id sub) ""))
              (tt--task-id-link-props (alist-get 'id sub))))
      (insert (or (alist-get 'title sub) ""))
      (insert "\n"))
    (insert "\n")))

(defun tt--render-relations (relations)
  "Insert a Relations section for RELATIONS list."
  (when relations
    (insert
     (propertize "Relations\n" 'face '(bold magit-section-heading)))
    (dolist (rel relations)
      (let ((rel-type (or (alist-get 'type rel) ""))
            (from-id (or (alist-get 'from_id rel) ""))
            (to-id (or (alist-get 'to_id rel) "")))
        (insert "  ")
        (insert (propertize (format "%-12s" rel-type) 'face 'shadow))
        (insert (propertize from-id 'face 'tt-task-id))
        (insert " → ")
        (insert (propertize to-id 'face 'tt-task-id))
        (insert "\n")))
    (insert "\n")))

(defun tt--render-comments (comments)
  "Insert a Comments section for COMMENTS list."
  (when comments
    (insert
     (propertize "Comments\n" 'face '(bold magit-section-heading)))
    (dolist (comment comments)
      (let* ((author (or (alist-get 'author comment) ""))
             (text
              (tt--normalize-text (or (alist-get 'body comment) "")))
             (date (or (alist-get 'created_at comment) "")))
        (insert (propertize (format "  %s" author) 'face 'bold))
        (insert (propertize (format "  %s\n" date) 'face 'shadow))
        (tt--insert-rich-block text 2)
        (insert "\n")))
    (insert "\n")))

(defun tt--format-iso-date (iso)
  "Format ISO8601 date string ISO as a short local date+time string."
  (when (and iso (not (string-empty-p iso)))
    (condition-case nil
        (format-time-string "%Y-%m-%d %H:%M" (date-to-time iso))
      (error
       iso))))

(defun tt--render-task (buf result)
  "Render RESULT (from `tt show --json') into BUF.
RESULT is an alist with keys task, subtasks, relations, comments."
  (when (buffer-live-p buf)
    (with-current-buffer buf
      (let* ((task (alist-get 'task result))
             (subtasks (alist-get 'subtasks result))
             (relations (alist-get 'relations result))
             (comments (alist-get 'comments result))
             (inhibit-read-only t)
             (priority (tt-task-priority task))
             (parent (tt-task-field task 'parent_id))
             (due
              (tt--format-iso-date (tt-task-field task 'due_date)))
             (created
              (tt--format-iso-date (tt-task-field task 'created_at)))
             (creator (tt-task-field task 'created_by)))
        (setq tt--current-task task)
        (erase-buffer)
        (insert
         (propertize (or (tt-task-title task) "(no title)")
                     'face
                     'bold))
        (insert "\n")
        (insert (propertize (make-string 60 ?─) 'face 'shadow))
        (insert "\n\n")
        (tt--render-field "ID" (tt-task-id task) 'tt-task-id)
        (tt--render-field "Status" (tt-task-status task))
        (tt--render-field "Priority"
                          (format "%s (%s)"
                                  (tt-priority-label priority)
                                  (tt-priority-name priority))
                          (tt-priority-face priority))
        (tt--render-field "Assignee" (tt-task-assignee task))
        (tt--render-field "Parent" parent 'tt-task-id)
        (tt--render-field "Due" due)
        (tt--render-field
         "Created"
         (when creator
           (format "%s  %s" creator (or created ""))))
        (insert "\n")
        (tt--render-long-field
         "Description" (tt-task-description task))
        (tt--render-subtasks subtasks)
        (tt--render-relations relations)
        (tt--render-comments comments)
        (tt--restore-refresh-state)))))

(defun tt-task-refresh (&optional _a _b)
  "Refresh the current task detail buffer."
  (interactive)
  (let ((id tt--task-id)
        (buf (current-buffer)))
    (tt--capture-refresh-state)
    (let ((inhibit-read-only t))
      (erase-buffer)
      (insert (propertize "Loading…\n" 'face 'shadow)))
    (tt-show id (lambda (result) (tt--render-task buf result))
             (lambda (msg)
               (when (buffer-live-p buf)
                 (with-current-buffer buf
                   (let ((inhibit-read-only t))
                     (erase-buffer)
                     (insert (propertize msg 'face 'error)))))))))

;;;###autoload
(defun tt-show-task (id &optional action)
  "Open the detail buffer for task ID."
  (interactive "sTask ID: ")
  (let ((buf (get-buffer-create (format "*tt-task: %s*" id))))
    (with-current-buffer buf
      (unless (derived-mode-p 'tt-task-mode)
        (tt-task-mode))
      (setq tt--task-id id)
      (tt-task-refresh))
    (pop-to-buffer buf action)))

(defun tt-show-task-split (id)
  "Open the detail buffer for task ID in a split window."
  (tt-show-task id
                '((display-buffer-reuse-window
                   display-buffer-pop-up-window)
                  (inhibit-same-window . t) (window-width . 0.45))))

;;;; Multi-line edit buffer

(defvar-keymap tt-edit-mode-map
  :doc
  "Keymap for `tt-edit-mode'."
  "C-c C-c"
  #'tt-edit-confirm
  "C-c C-k"
  #'tt-edit-abort)

(define-derived-mode
 tt-edit-mode text-mode "TT Edit"
 "Mode for editing a tt task field or composing a comment.
Confirm with \\[tt-edit-confirm], abort with \\[tt-edit-abort].")

(defvar-local tt--edit-task-id nil)
(defvar-local tt--edit-type nil) ; 'description or 'comment
(defvar-local tt--edit-origin nil)

(defun tt-edit-confirm ()
  "Save the edited field and close the edit buffer."
  (interactive)
  (let ((value (buffer-string))
        (id tt--edit-task-id)
        (type tt--edit-type)
        (origin tt--edit-origin))
    (if (eq type 'comment)
        (tt--call (list "comment" id value)
                  (lambda (_)
                    (message "tt: comment added to %s" id)
                    (when (buffer-live-p origin)
                      (with-current-buffer origin
                        (tt--refresh-current-buffer))))
                  #'message)
      (tt--call (list "update" id "--description" value)
                (lambda (_)
                  (message "tt: updated %s" id)
                  (when (buffer-live-p origin)
                    (with-current-buffer origin
                      (tt--refresh-current-buffer))))
                #'message))
    (quit-window t)))

(defun tt-edit-abort ()
  "Discard edits and close the edit buffer."
  (interactive)
  (quit-window t))

(defun tt--open-edit-buffer (task type)
  "Open an edit buffer for TASK field TYPE ('description or 'comment)."
  (let* ((id (tt-task-id task))
         (current
          (pcase type
            ('description (or (tt-task-description task) ""))
            (_ "")))
         (buf (get-buffer-create (format "*tt-edit: %s %s*" id type)))
         (origin (current-buffer)))
    (with-current-buffer buf
      (tt-edit-mode)
      (erase-buffer)
      (insert current)
      (setq
       tt--edit-task-id id
       tt--edit-type type
       tt--edit-origin origin))
    (pop-to-buffer buf)
    (message "C-c C-c to save, C-c C-k to abort")))

;;;; Transient action menus

(transient-define-prefix
 tt-edit-dispatch () "Edit fields of the task at point."
 ["Edit field"
  ("t" "Title" tt-edit-title-at-point)
  ("a" "Assignee" tt-edit-assignee-at-point)
  ("s" "Status" tt-edit-status-at-point)
  ("p" "Priority" tt-edit-priority-at-point)
  ("d" "Description" tt-edit-description-at-point)])

(transient-define-prefix
 tt-dispatch () "Main tt action menu."
 ["Task"
  ("c" "Create" tt-create-dispatch)
  ("e" "Edit..." tt-edit-dispatch)]
 ["Status" ("C"
   "Claim (in progress)"
   tt-claim-task-at-point)
  ("x" "Done" tt-done-task-at-point)]
 ["Views"
  ("s" "Status" tt-status)
  ("v" "Graph" tt-graph)
  ("D" "Dashboard (all projects)" tt-dashboard)
  ("G" "Dashboard: group by project/status" tt-dashboard-toggle-grouping)
  ("a" "Toggle done" tt-toggle-include-done)]
 ["Comments & Relations" ("m"
   "Comment (minibuffer)"
   tt-add-comment-at-point)
  ("M"
   "Comment (buffer)"
   tt-add-comment-multiline-at-point)
  ("r" "Add relation" tt-relate-at-point)])

(defun tt--read-parent-option (prompt _initial-input _history)
  "Read a parent task ID for a transient option using PROMPT."
  (tt--read-task-id prompt))

(transient-define-prefix
 tt-create-dispatch () "Create a new tt task."
 ["Options" ("-p"
   "Priority"
   "--priority="
   :choices ("0" "1" "2" "3" "4"))
  ("-a" "Assignee" "--assignee=")
  ("-P"
   "Parent"
   "--parent="
   :reader tt--read-parent-option
   :always-read t)]
 ["Create" ("c" "Create task" tt--do-create)])

(defun tt--do-create (&optional args)
  "Create a task with ARGS from `tt-create-dispatch'."
  (interactive (list (transient-args 'tt-create-dispatch)))
  (let* ((title (read-string "Title: "))
         (priority (transient-arg-value "--priority=" args))
         (assignee (transient-arg-value "--assignee=" args))
         (parent (transient-arg-value "--parent=" args))
         (cmd
          (append
           (list "add" title)
           (when (and priority (not (string-empty-p priority)))
             (list "--priority" priority))
           (when (and assignee (not (string-empty-p assignee)))
             (list "--assignee" assignee))
           (when (and parent (not (string-empty-p parent)))
             (list "--parent" parent)))))
    (let ((default-directory (tt--project-root)))
      (tt--call cmd
                (lambda (_)
                  (message "tt: task created")
                  (tt--refresh-current-buffer))
                #'message))))

(defalias 'tt-create-task #'tt-create-dispatch)

(defun tt-claim-task-at-point ()
  "Mark the task at point as in_progress."
  (interactive)
  (let* ((task (tt--require-task-at-point))
         (id (tt-task-id task)))
    (tt--call (list "update" id "--status" "in_progress")
              (lambda (_)
                (message "tt: claimed %s" id)
                (tt--refresh-current-buffer))
              #'message)))

(defun tt-done-task-at-point ()
  "Mark the task at point as done."
  (interactive)
  (let* ((task (tt--require-task-at-point))
         (id (tt-task-id task)))
    (tt--call (list "done" id)
              (lambda (_)
                (message "tt: done %s" id)
                (tt--refresh-current-buffer))
              #'message)))

(defun tt-edit-title-at-point ()
  "Edit the title of the task at point."
  (interactive)
  (let* ((task (tt--require-task-at-point))
         (id (tt-task-id task))
         (title (read-string "Title: " (tt-task-title task))))
    (tt--call (list "update" id "--title" title)
              (lambda (_)
                (message "tt: updated %s title" id)
                (tt--refresh-current-buffer))
              #'message)))

(defun tt-edit-assignee-at-point ()
  "Edit the assignee of the task at point."
  (interactive)
  (let* ((task (tt--require-task-at-point))
         (id (tt-task-id task))
         (assignee
          (read-string "Assignee: " (tt-task-assignee task))))
    (tt--call (list "update" id "--assignee" assignee)
              (lambda (_)
                (message "tt: updated %s assignee" id)
                (tt--refresh-current-buffer))
              #'message)))

(defconst tt--status-choices
  '("open"
    "backlog"
    "ready"
    "in_progress"
    "blocked"
    "in_review"
    "done"
    "cancelled")
  "Valid status values for tt tasks.")

(defconst tt--priority-choice-values '(0 1 2 3 4)
  "Priority values offered when editing a tt task.")

(defun tt--priority-choice (priority)
  (format "%d (%s)" priority (tt-priority-name priority)))

(defun tt-edit-status-at-point ()
  "Edit the status of the task at point."
  (interactive)
  (let* ((task (tt--require-task-at-point))
         (id (tt-task-id task))
         (current (or (tt-task-status task) "open"))
         (status
          (completing-read (format "Status (current %s): "
                                   current)
                           tt--status-choices
                           nil t nil nil current)))
    (tt--call (list "update" id "--status" status)
              (lambda (_)
                (message "tt: updated %s status to %s" id status)
                (tt--refresh-current-buffer))
              #'message)))

(defun tt-edit-priority-at-point ()
  "Edit the priority of the task at point."
  (interactive)
  (let* ((task (tt--require-task-at-point))
         (id (tt-task-id task))
         (current-value (or (tt-task-priority task) 2))
         (current-choice (tt--priority-choice current-value))
         (choices
          (mapcar #'tt--priority-choice tt--priority-choice-values))
         (choice
          (completing-read (format "Priority (current %s): "
                                   current-choice)
                           (lambda (string pred action)
                             (if (eq action 'metadata)
                                 '(metadata
                                   (display-sort-function . identity)
                                   (cycle-sort-function . identity))
                               (complete-with-action
                                action choices string pred)))
                           nil t nil nil current-choice))
         (priority (car (split-string choice " " t))))
    (tt--call (list "update" id "--priority" priority)
              (lambda (_)
                (message "tt: updated %s priority to %s (%s)"
                         id priority
                         (tt-priority-name
                          (string-to-number priority)))
                (tt--refresh-current-buffer))
              #'message)))

(defun tt-edit-description-at-point ()
  "Edit the description of the task at point in a dedicated buffer."
  (interactive)
  (tt--open-edit-buffer (tt--require-task-at-point) 'description))

(defun tt-add-comment-at-point ()
  "Add a single-line comment to the task at point via the minibuffer."
  (interactive)
  (let* ((task (tt--require-task-at-point))
         (id (tt-task-id task))
         (text (read-string (format "Comment on %s: " id))))
    (unless (string-empty-p (string-trim text))
      (tt--call (list "comment" id text)
                (lambda (_)
                  (message "tt: comment added to %s" id)
                  (tt--refresh-current-buffer))
                #'message))))

(defun tt-add-comment-multiline-at-point ()
  "Add a multi-line comment to the task at point in a dedicated buffer."
  (interactive)
  (let* ((task (tt--require-task-at-point))
         (id (tt-task-id task))
         (buf (get-buffer-create (format "*tt-comment: %s*" id)))
         (origin (current-buffer)))
    (with-current-buffer buf
      (tt-edit-mode)
      (erase-buffer)
      (setq
       tt--edit-task-id id
       tt--edit-type 'comment
       tt--edit-origin origin))
    (pop-to-buffer buf)
    (message "C-c C-c to post, C-c C-k to abort")))

(defun tt-relate-at-point ()
  "Add a relation from the task at point to another task."
  (interactive)
  (let* ((task (tt--require-task-at-point))
         (id (tt-task-id task))
         (type
          (completing-read
           "Relation type: " '("blocks" "duplicates" "related")
           nil t))
         (to-id (read-string (format "Task %s %s → : " id type))))
    (unless (string-empty-p (string-trim to-id))
      (tt--call (list "relate" id type to-id)
                (lambda (_)
                  (message "tt: %s %s %s" id type to-id)
                  (tt--refresh-current-buffer))
                #'message))))

(defun tt-copy-id-at-point ()
  "Copy the ID of the task at point to the kill ring."
  (interactive)
  (let ((id (tt-task-id (tt--require-task-at-point))))
    (kill-new id)
    (message "tt: copied %s" id)))

;;;; consult and embark integration

(defun tt--candidates ()
  "Return a list of (DISPLAY-STRING . task-alist) for all open tasks."
  (let ((tasks (tt--call-sync '("ls"))))
    (mapcar
     (lambda (task)
       (let* ((id (tt-task-id task))
              (title (or (tt-task-title task) ""))
              (priority (tt-task-priority task))
              (p-label (tt-priority-label priority))
              (p-face (tt-priority-face priority))
              (status (tt-task-status task))
              (icon (tt--status-icon status))
              (display
               (concat
                (propertize (format "%-8s" id) 'face 'tt-task-id)
                (propertize (format " %-4s " p-label) 'face p-face)
                (propertize (format "%-2s " icon)
                            'face
                            'shadow)
                title)))
         (cons (propertize display 'tt-id id) task)))
     tasks)))

(defun tt--read-task-id (prompt)
  "Prompt with PROMPT and return a selected task ID via fuzzy search."
  (let* ((candidates (tt--candidates))
         (display-list (mapcar #'car candidates)))
    (if (require 'consult nil t)
        (let ((sel
               (consult--read
                display-list
                :prompt prompt
                :category 'tt-task-id
                :require-match t
                :sort nil)))
          (get-text-property 0 'tt-id sel))
      (let ((sel (completing-read prompt display-list nil t)))
        (get-text-property 0 'tt-id sel)))))

;;;###autoload
(defun consult-tt ()
  "Search tt tasks interactively and open the selected one."
  (interactive)
  (when-let* ((id (tt--read-task-id "Task: ")))
    (tt-show-task id)))

(with-eval-after-load 'embark
  (defvar-keymap embark-tt-task-map
    :doc "Embark actions for tt task IDs."
    :parent
    embark-general-map
    "RET"
    #'tt-show-task
    "x"
    #'tt-done-from-id)

  (add-to-list
   'embark-keymap-alist '(tt-task-id . embark-tt-task-map))

  (defun tt-done-from-id (id)
    "Mark task ID as done (for embark)."
    (interactive "sTask ID: ")
    (tt--call (list "done" id) (lambda (_) (message "tt: done %s" id))
              #'message)))

(when (boundp 'jrdn--map)
  (keymap-set jrdn--map "t" #'tt-status))

(provide 'tt)

;;; 911-tt.el ends here
