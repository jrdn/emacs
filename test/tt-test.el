;;; tt-test.el --- ERT tests for tt.el status rendering -*- lexical-binding: t -*-

;;; Commentary:

;; Run with (from repo root):
;;   emacs --batch \
;;     -L ~/.emacs.d/elpaca/builds/markdown-mode \
;;     -L ~/.emacs.d/elpaca/builds/magit-section \
;;     -L ~/.emacs.d/elpaca/builds/transient \
;;     -L ~/.emacs.d/elpaca/builds/compat \
;;     -L ~/.emacs.d/elpaca/builds/dash \
;;     -L ~/.emacs.d/elpaca/builds/cond-let \
;;     -L ~/.emacs.d/elpaca/builds/llama \
;;     -l ert -l test/tt-test.el \
;;     -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(let ((src-dir (expand-file-name "../src" (file-name-directory (or load-file-name buffer-file-name)))))
  (add-to-list 'load-path src-dir)
  (load (expand-file-name "911-tt.el" src-dir)))

(defconst tt-test--sample-tasks
  '(((id . "tt-1") (title . "Ready task") (status . "ready") (priority . 1))
    ((id . "tt-2") (title . "Backlog task") (status . "backlog") (priority . 3))
    ((id . "tt-3") (title . "Done task") (status . "done") (priority . 2))
    ((id . "tt-4") (title . "Cancelled task") (status . "cancelled") (priority . 2)))
  "Sample tt tasks covering default-visible and toggle-visible statuses.")

(ert-deftest tt-render-status/shows-backlog-by-default ()
  "Backlog is visible before toggling done/cancelled tasks on."
  (let ((buf (generate-new-buffer "*tt-test-backlog-default*")))
    (unwind-protect
        (progn
          (with-current-buffer buf
            (tt-status-mode)
            (setq tt--buffer-root "/tmp/"
                  tt--include-done nil))
          (tt--render-status buf tt-test--sample-tasks)
          (with-current-buffer buf
            (let ((text (buffer-string)))
              (should (string-match "hiding done/cancelled" text))
              (should (string-match "Backlog" text))
              (should (string-match "tt-2" text))
              (should-not (string-match "tt-3" text))
              (should-not (string-match "tt-4" text)))))
      (kill-buffer buf))))

(ert-deftest tt-render-status/toggle-shows-done-and-cancelled ()
  "Done and cancelled tasks appear when include-done is enabled."
  (let ((buf (generate-new-buffer "*tt-test-include-done*")))
    (unwind-protect
        (progn
          (with-current-buffer buf
            (tt-status-mode)
            (setq tt--buffer-root "/tmp/"
                  tt--include-done t))
          (tt--render-status buf tt-test--sample-tasks)
          (with-current-buffer buf
            (let ((text (buffer-string)))
              (should (string-match "including done/cancelled" text))
              (should (string-match "Done / Cancelled" text))
              (should (string-match "tt-3" text))
              (should (string-match "tt-4" text)))))
      (kill-buffer buf))))

(ert-deftest tt-format-task-line/splits-comment-and-subtask-counts ()
  "Overview suffixes show comments as c:N and subtasks as t:N."
  (let* ((task '((id . "tt-5") (title . "Counted task") (status . "open")
                 (priority . 2) (comment_count . 2) (subtask_count . 3)))
         (layout (tt--compute-overview-layout (current-buffer) (list task)))
         (line (substring-no-properties
                (apply #'concat (delq nil (tt--format-task-line task layout))))))
    (should (string-match "c:2 t:3" line))))

(ert-deftest tt-enrich-with-counts/overwrites-stale-comment-count ()
  "Enrichment replaces stale list counts and tracks subtasks separately."
  (let* ((tasks '(((id . "tt-5") (title . "Parent") (comment_count . 3))))
         enriched)
    (cl-letf (((symbol-function 'tt--call)
               (lambda (_args callback &optional _error-callback)
                 (funcall callback
                          '((comments . nil)
                            (subtasks . (((id . "tt-child-1")
                                          (title . "Child")))))))))
      (tt--enrich-with-counts tasks (lambda (result) (setq enriched result))))
    (should (= 0 (tt-task-comment-count (car enriched))))
    (should (= 1 (tt-task-subtask-count (car enriched))))))

(ert-deftest tt-create/omits-priority-when-unset ()
  "Creating a task without a priority lets the tt CLI apply its default."
  (let (called)
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "Test task"))
              ((symbol-function 'tt--project-root) (lambda () "/tmp/"))
              ((symbol-function 'tt--refresh-current-buffer) #'ignore)
              ((symbol-function 'tt--call)
               (lambda (args callback &optional _error-callback)
                 (setq called args)
                 (funcall callback '()))))
      (tt--do-create nil))
    (should (equal '("add" "Test task") called))))

(ert-deftest tt-create/includes-priority-when-set ()
  "Creating a task with an explicit priority passes it to tt."
  (let (called)
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "Test task"))
              ((symbol-function 'tt--project-root) (lambda () "/tmp/"))
              ((symbol-function 'tt--refresh-current-buffer) #'ignore)
              ((symbol-function 'tt--call)
               (lambda (args callback &optional _error-callback)
                 (setq called args)
                 (funcall callback '()))))
      (tt--do-create '("--priority=1")))
    (should (equal '("add" "Test task" "--priority" "1") called))))

(ert-deftest tt-create/includes-parent-when-set ()
  "Creating a task with an explicit parent passes it to tt."
  (let (called)
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "Test task"))
              ((symbol-function 'tt--project-root) (lambda () "/tmp/"))
              ((symbol-function 'tt--refresh-current-buffer) #'ignore)
              ((symbol-function 'tt--call)
               (lambda (args callback &optional _error-callback)
                 (setq called args)
                 (funcall callback '()))))
      (tt--do-create '("--parent=tt-parent")))
    (should (equal '("add" "Test task" "--parent" "tt-parent") called))))

(ert-deftest tt-create/read-parent-option-uses-task-picker ()
  "The create parent transient option delegates to the task picker."
  (let (prompt-seen)
    (cl-letf (((symbol-function 'tt--read-task-id)
               (lambda (prompt)
                 (setq prompt-seen prompt)
                 "tt-parent")))
      (should (equal "tt-parent"
                     (tt--read-parent-option "Parent: " nil nil)))
      (should (equal "Parent: " prompt-seen)))))

(ert-deftest tt-render-long-field/fontifies-markdown-headings ()
  "Markdown headings receive heading styling in long fields."
  (let ((buf (generate-new-buffer "*tt-test-markdown-field*")))
    (unwind-protect
        (with-current-buffer buf
          (tt--render-long-field "Description" "# Heading\n- item\n")
          (goto-char (point-min))
          (re-search-forward "Heading")
          (should (equal 'markdown-header-face-1
                         (get-text-property (match-beginning 0) 'face)))
          (re-search-forward "- ")
          (should (equal 'markdown-list-face
                         (get-text-property (match-beginning 0) 'face))))
      (kill-buffer buf))))

(ert-deftest tt-render-long-field/preserves-markdown-list-lines ()
  "Markdown list items are rendered as separate lines."
  (let ((buf (generate-new-buffer "*tt-test-markdown-list*")))
    (unwind-protect
        (with-current-buffer buf
          (tt--render-long-field "Description" "- first\\n- second")
          (should (equal "Description\n- first\n- second\n\n" (buffer-string))))
      (kill-buffer buf))))

(ert-deftest tt-render-long-field/does-not-reflow-prose ()
  "Long prose stays on its original line and is only wrapped visually."
  (let ((buf (generate-new-buffer "*tt-test-markdown-prose*"))
        (text "This is a long prose paragraph that should stay as a single source line in the rendered buffer instead of being hard-wrapped before display."))
    (unwind-protect
        (with-current-buffer buf
          (tt--render-long-field "Description" text)
          (should (equal (concat "Description\n" text "\n\n")
                         (buffer-string))))
      (kill-buffer buf))))

(ert-deftest tt-render-comments/decodes-and-indents-markdown-blocks ()
  "Comment blocks normalize escaped newlines and keep markdown indentation."
  (let ((buf (generate-new-buffer "*tt-test-comments*")))
    (unwind-protect
        (with-current-buffer buf
          (tt--render-comments
           '(((author . "alice")
              (created_at . "2026-05-18T12:00:00Z")
              (body . "# Note\\n- first\\n- second"))))
          (should (equal
                   "Comments\n  alice  2026-05-18T12:00:00Z\n  # Note\n  - first\n  - second\n\n\n"
                   (buffer-string)))
          (goto-char (point-min))
          (re-search-forward "Note")
          (should (equal 'markdown-header-face-1
                         (get-text-property (match-beginning 0) 'face))))
      (kill-buffer buf))))

(ert-deftest tt-render-subtasks/makes-ids-clickable ()
  "Rendered subtask IDs carry the open-task keymap and task ID text property."
  (let ((buf (generate-new-buffer "*tt-test-subtasks*")))
    (unwind-protect
        (with-current-buffer buf
          (tt--render-subtasks
           '(((id . "tt-child")
              (title . "Child")
              (status . "ready"))))
          (goto-char (point-min))
          (search-forward "tt-child")
          (should (equal "tt-child"
                         (get-text-property (match-beginning 0) 'tt-task-id)))
          (should (keymapp (get-text-property (match-beginning 0) 'keymap)))
          (should (equal "RET or mouse-1: open subtask"
                         (get-text-property (match-beginning 0) 'help-echo)))
      (kill-buffer buf)))))

(ert-deftest tt-open-task-id-link-opens-split ()
  "Opening a linked task ID uses the split task detail view."
  (let ((buf (generate-new-buffer "*tt-test-link-open*"))
        opened)
    (unwind-protect
        (with-current-buffer buf
          (tt--render-subtasks
           '(((id . "tt-child")
              (title . "Child")
              (status . "ready"))))
          (cl-letf (((symbol-function 'tt-show-task-split)
                     (lambda (id) (setq opened id))))
            (goto-char (point-min))
            (search-forward "tt-child")
            (tt--open-task-id-link-at-point))
          (should (equal "tt-child" opened)))
      (kill-buffer buf))))

;;; tt-test.el ends here
