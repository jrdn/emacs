;;; 257-gh-pr-review.el --- Review GitHub pull requests in Emacs -*- lexical-binding: t -*-

;; Package-Requires: ((emacs "29.1") (magit-section "3.0") (transient "0.4.0"))

;;; Commentary:

;; A diff-centred pull request review buffer, driven by the gh CLI and
;; rendered with magit-section.  Reached from the `gh-prs' dashboard
;; (`gh-prs-review-at-point', `gh-prs-ediff-at-point').
;;
;; Inline comments are staged locally and submitted together as one review
;; (`gh-pr-review-submit'); PR-level comments and thread replies are posted
;; immediately.  Ported from the earlier pr-review.el.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'gh-prs)
(require 'magit-diff nil t)

(declare-function magit-current-section "magit-section" ())
(declare-function gh-prs--repo-directory "gh-prs" (name-with-owner))
(declare-function ediff-buffers "ediff" (buffer-A buffer-B &optional startup-hooks job-name))

;;;; Faces

(defface gh-pr-review-author '((t :inherit font-lock-keyword-face :weight bold))
  "Comment author."
  :group 'gh-prs)

(defface gh-pr-review-meta '((t :inherit shadow))
  "Metadata lines and comment dates."
  :group 'gh-prs)

(defface gh-pr-review-pending '((t :inherit diff-changed :extend t :slant italic))
  "Staged, not yet submitted, comment."
  :group 'gh-prs)

;; Not `magit-diff-added' and `magit-diff-removed': magit-delta remaps those
;; to `default' everywhere.
(defface gh-pr-review-added
  '((((background light)) :background "#ddffdd" :extend t)
    (t :background "#335533" :extend t))
  "Background of an added line."
  :group 'gh-prs)

(defface gh-pr-review-removed
  '((((background light)) :background "#ffdddd" :extend t)
    (t :background "#553333" :extend t))
  "Background of a removed line."
  :group 'gh-prs)

(defface gh-pr-review-added-marker
  '((t :inherit diff-indicator-added :inverse-video t :weight bold))
  "The \"+\" gutter of an added line."
  :group 'gh-prs)

(defface gh-pr-review-removed-marker
  '((t :inherit diff-indicator-removed :inverse-video t :weight bold))
  "The \"-\" gutter of a removed line."
  :group 'gh-prs)

;;;; State

(defvar-local gh-pr-review--repo nil)
(defvar-local gh-pr-review--number nil)
(defvar-local gh-pr-review--pr nil "PR metadata alist from `gh pr view'.")
(defvar-local gh-pr-review--files nil "Parsed diff, a list of `gh-pr-review--file'.")
(defvar-local gh-pr-review--review-comments nil "Inline review comments.")
(defvar-local gh-pr-review--issue-comments nil "PR-level comments.")
(defvar-local gh-pr-review--pending nil
  "Staged inline comments, newest first: plists of :path :line :side :body.")

;;;; gh helpers

(defun gh-pr-review--gh (input &rest args)
  "Run gh with ARGS, feeding INPUT on stdin when non-nil; return stdout.
Signal a `user-error' carrying gh's own message on failure."
  (let ((errfile (make-temp-file "gh-pr-review")))
    (unwind-protect
        (with-temp-buffer
          (let ((exit
                 (if input
                     (progn
                       (insert input)
                       (apply #'call-process-region (point-min) (point-max)
                              gh-prs-executable t (list t errfile) nil args))
                   (apply #'call-process gh-prs-executable nil
                          (list t errfile) nil args))))
            (if (zerop exit)
                (buffer-string)
              (user-error "gh %s failed: %s" (car args)
                          (string-trim
                           (concat (with-temp-buffer
                                     (insert-file-contents errfile)
                                     (buffer-string))
                                   " " (buffer-string)))))))
      (delete-file errfile))))

(defun gh-pr-review--api-list (endpoint)
  "Return every item of the paginated list at ENDPOINT."
  (apply #'append
         (gh-prs--parse-json
          (gh-pr-review--gh nil "api" "--paginate" "--slurp" endpoint))))

;;;; Diff parsing

(cl-defstruct gh-pr-review--file path hunks)
(cl-defstruct gh-pr-review--hunk header lines)
(cl-defstruct gh-pr-review--line type content old new)

(defun gh-pr-review--parse-diff (text)
  "Parse unified diff TEXT into a list of `gh-pr-review--file'.
Line numbers are tracked per side so comments can address LEFT/RIGHT."
  (let (files file hunk old new)
    (dolist (raw (split-string text "\n"))
      (cond
       ((string-match "^diff --git a/.+ b/\\(.+\\)$" raw)
        (setq file (make-gh-pr-review--file :path (match-string 1 raw))
              hunk nil)
        (push file files))
       ((and file
             (string-match
              "^@@ -\\([0-9]+\\)\\(?:,[0-9]+\\)? \\+\\([0-9]+\\)" raw))
        (setq old (string-to-number (match-string 1 raw))
              new (string-to-number (match-string 2 raw))
              hunk (make-gh-pr-review--hunk :header raw))
        (push hunk (gh-pr-review--file-hunks file)))
       ;; Before the first hunk everything is file header (---, +++, index…).
       ;; Inside one, "--- x" is a legitimate removed line.
       ((null hunk))
       ((string-prefix-p " " raw)
        (push (make-gh-pr-review--line
               :type 'context :content (substring raw 1) :old old :new new)
              (gh-pr-review--hunk-lines hunk))
        (cl-incf old)
        (cl-incf new))
       ((string-prefix-p "+" raw)
        (push (make-gh-pr-review--line
               :type 'add :content (substring raw 1) :new new)
              (gh-pr-review--hunk-lines hunk))
        (cl-incf new))
       ((string-prefix-p "-" raw)
        (push (make-gh-pr-review--line
               :type 'remove :content (substring raw 1) :old old)
              (gh-pr-review--hunk-lines hunk))
        (cl-incf old))))
    (dolist (f files)
      (setf (gh-pr-review--file-hunks f)
            (nreverse (gh-pr-review--file-hunks f)))
      (dolist (h (gh-pr-review--file-hunks f))
        (setf (gh-pr-review--hunk-lines h)
              (nreverse (gh-pr-review--hunk-lines h)))))
    (nreverse files)))

;;;; Syntax highlighting

(defun gh-pr-review--mode-for (path)
  "Return the major mode `auto-mode-alist' picks for PATH, or nil."
  (let ((mode (assoc-default path auto-mode-alist #'string-match-p)))
    (when (and mode (symbolp mode))
      (if (fboundp 'major-mode-remap)
          (major-mode-remap mode)
        mode))))

(defun gh-pr-review--fontify (mode lines)
  "Return the content of diff LINES as strings fontified by MODE.
The content is returned unfontified if MODE is nil or fails."
  (let ((contents (mapcar #'gh-pr-review--line-content lines)))
    (or (and mode
             (ignore-errors
               (with-temp-buffer
                 (insert (string-join contents "\n"))
                 ;; Some modes announce their indentation setup.
                 (let ((inhibit-message t)
                       (message-log-max nil))
                   ;; No hooks: only the font-lock rules are wanted.
                   (delay-mode-hooks (funcall mode))
                   (font-lock-ensure))
                 (split-string (buffer-string) "\n"))))
        contents)))

(defun gh-pr-review--highlight-hunk (mode lines)
  "Return a table from each of diff LINES to its content fontified by MODE.
The old and new sides are fontified separately, so that a removed line
cannot change how the added ones parse, and vice versa."
  (let ((result (make-hash-table :test #'eq)))
    (dolist (skip '(add remove))        ; context takes the new side
      (let ((side (seq-remove
                   (lambda (l) (eq (gh-pr-review--line-type l) skip))
                   lines)))
        (cl-mapc (lambda (l text) (puthash l text result))
                 side (gh-pr-review--fontify mode side))))
    result))

;;;; Comment lookup

(defun gh-pr-review--roots-at (path line side)
  "Return top-level review comments on PATH at LINE of SIDE."
  (seq-filter
   (lambda (c)
     (and (equal (alist-get 'path c) path)
          (eql (alist-get 'line c) line)
          (equal (alist-get 'side c) side)
          (not (alist-get 'in_reply_to_id c))))
   gh-pr-review--review-comments))

(defun gh-pr-review--replies-to (id)
  "Return the replies to review comment ID."
  (seq-filter (lambda (c) (eql (alist-get 'in_reply_to_id c) id))
              gh-pr-review--review-comments))

(defun gh-pr-review--pending-at (path line side)
  "Return staged comments on PATH at LINE of SIDE."
  (seq-filter
   (lambda (p)
     (and (equal (plist-get p :path) path)
          (eql (plist-get p :line) line)
          (equal (plist-get p :side) side)))
   (reverse gh-pr-review--pending)))

;;;; Rendering

(defun gh-pr-review--insert-comment (c indent)
  "Insert comment alist C indented by INDENT columns."
  (let ((pad (make-string indent ?\s))
        (date (alist-get 'created_at c)))
    (insert pad
            (propertize (format "@%s" (alist-get 'login (alist-get 'user c)))
                        'face 'gh-pr-review-author)
            (propertize (format "  %s\n" (if date (substring date 0 10) ""))
                        'face 'gh-pr-review-meta))
    (dolist (line (split-string (or (alist-get 'body c) "") "\n"))
      (insert pad line "\n"))))

(defun gh-pr-review--insert-annotations (path line side)
  "Insert threads and staged comments attached to PATH:LINE on SIDE."
  (dolist (root (gh-pr-review--roots-at path line side))
    (magit-insert-section (gh-pr-review-thread (alist-get 'id root))
      (gh-pr-review--insert-comment root 4)
      (dolist (reply (gh-pr-review--replies-to (alist-get 'id root)))
        (gh-pr-review--insert-comment reply 6))))
  (dolist (p (gh-pr-review--pending-at path line side))
    (magit-insert-section (gh-pr-review-pending p)
      (insert (propertize (format "    [pending] %s\n" (plist-get p :body))
                          'face 'gh-pr-review-pending)))))

(defun gh-pr-review--insert-line (path ln content)
  "Insert diff line LN of PATH, shown as CONTENT, followed by its comments."
  (let* ((type (gh-pr-review--line-type ln))
         (old (gh-pr-review--line-old ln))
         (new (gh-pr-review--line-new ln))
         (side (if (eq type 'remove) "LEFT" "RIGHT"))
         (line (if (eq type 'remove) old new))
         (start (point)))
    (insert (pcase type
              ('add (propertize " + " 'face 'gh-pr-review-added-marker))
              ('remove (propertize " - " 'face 'gh-pr-review-removed-marker))
              (_ "   "))
            content "\n")
    ;; Appended, so syntax colours win and the diff face fills in the rest.
    (pcase type
      ('add (add-face-text-property start (point) 'gh-pr-review-added t))
      ('remove (add-face-text-property start (point) 'gh-pr-review-removed t)))
    (add-text-properties
     start (point)
     (list 'gh-pr-review-path path
           'gh-pr-review-line line
           'gh-pr-review-side side))
    (dolist (key (if (eq type 'context)
                     (list (cons "RIGHT" new) (cons "LEFT" old))
                   (list (cons side line))))
      (gh-pr-review--insert-annotations path (cdr key) (car key)))))

(defun gh-pr-review--render ()
  "Render the review buffer from its buffer-local state."
  (let ((inhibit-read-only t)
        (pr gh-pr-review--pr)
        (pos (point))
        (windows (get-buffer-window-list (current-buffer) nil t)))
    (erase-buffer)
    (magit-insert-section (gh-pr-review-root)
      (insert (propertize (format "#%d  %s\n" gh-pr-review--number
                                  (alist-get 'title pr))
                          'face 'magit-section-heading)
              (propertize
               (format "[%s]  @%s  %s → %s  %d files  +%d -%d%s\n\n"
                       (if (alist-get 'isDraft pr) "DRAFT" (alist-get 'state pr))
                       (alist-get 'login (alist-get 'author pr))
                       (alist-get 'headRefName pr) (alist-get 'baseRefName pr)
                       (alist-get 'changedFiles pr)
                       (alist-get 'additions pr) (alist-get 'deletions pr)
                       (if gh-pr-review--pending
                           (format "  (%d pending)" (length gh-pr-review--pending))
                         ""))
               'face 'gh-pr-review-meta))
      (let ((body (string-trim (or (alist-get 'body pr) ""))))
        (unless (string-empty-p body)
          (magit-insert-section (gh-pr-review-body nil t)
            (magit-insert-heading "Description")
            (insert body "\n\n"))))
      (magit-insert-section (gh-pr-review-files)
        (magit-insert-heading
          (format "Files changed (%d)" (length gh-pr-review--files)))
        (dolist (file gh-pr-review--files)
          (let* ((path (gh-pr-review--file-path file))
                 (mode (gh-pr-review--mode-for path)))
            (magit-insert-section (gh-pr-review-file path)
              (magit-insert-heading
                (propertize (format "  %s" path) 'gh-pr-review-path path))
              (dolist (hunk (gh-pr-review--file-hunks file))
                (magit-insert-section (gh-pr-review-hunk hunk)
                  (magit-insert-heading
                    (propertize (concat "  " (gh-pr-review--hunk-header hunk))
                                'face 'magit-diff-hunk-heading
                                'gh-pr-review-path path))
                  (let* ((lines (gh-pr-review--hunk-lines hunk))
                         (shown (gh-pr-review--highlight-hunk mode lines)))
                    (dolist (ln lines)
                      (gh-pr-review--insert-line
                       path ln (gethash ln shown))))))
              (insert "\n")))))
      (when gh-pr-review--issue-comments
        (magit-insert-section (gh-pr-review-comments)
          (magit-insert-heading
            (format "Comments (%d)" (length gh-pr-review--issue-comments)))
          (dolist (c gh-pr-review--issue-comments)
            (gh-pr-review--insert-comment c 0)
            (insert "\n")))))
    ;; erase-buffer sends point, and every window's point, to the edges.
    (goto-char (min pos (point-max)))
    (dolist (w windows)
      (set-window-point w (point)))))

;;;; Fetching

(defun gh-pr-review-refresh (&rest _)
  "Re-fetch the pull request and re-render, keeping staged comments."
  (interactive)
  (let ((repo gh-pr-review--repo)
        (n gh-pr-review--number))
    (message "Fetching %s#%s…" repo n)
    (setq gh-pr-review--pr
          (gh-prs--parse-json
           (gh-pr-review--gh
            nil "pr" "view" (number-to-string n) "--repo" repo "--json"
            "title,body,state,isDraft,author,headRefName,headRefOid,baseRefName,additions,deletions,changedFiles")))
    (setq gh-pr-review--files
          (gh-pr-review--parse-diff
           (gh-pr-review--gh nil "pr" "diff" (number-to-string n) "--repo" repo))
          gh-pr-review--review-comments
          (gh-pr-review--api-list
           (format "/repos/%s/pulls/%s/comments?per_page=100" repo n))
          gh-pr-review--issue-comments
          (gh-pr-review--api-list
           (format "/repos/%s/issues/%s/comments?per_page=100" repo n)))
    (gh-pr-review--render)
    (message "%s#%s loaded." repo n)))

;;;; Composing

(defvar-local gh-pr-review--on-finish nil
  "Function called with the composed text when the compose buffer is finished.")

(defvar-keymap gh-pr-review-compose-mode-map
  "C-c C-c" #'gh-pr-review-compose-finish
  "C-c C-k" #'gh-pr-review-compose-abort)

(define-derived-mode gh-pr-review-compose-mode text-mode "PR-Compose"
  "Buffer for writing a pull request comment.")

(defun gh-pr-review--compose (description on-finish)
  "Pop a compose buffer for DESCRIPTION; call ON-FINISH with the text."
  (let ((buf (generate-new-buffer "*PR Comment*")))
    (with-current-buffer buf
      (gh-pr-review-compose-mode)
      (setq gh-pr-review--on-finish on-finish
            header-line-format
            (format " %s — C-c C-c to save, C-c C-k to cancel" description)))
    (pop-to-buffer buf)))

(defun gh-pr-review-compose-finish ()
  "Finish composing and hand the text to its owner."
  (interactive)
  (let ((body (string-trim (buffer-string)))
        (fn gh-pr-review--on-finish))
    (when (string-empty-p body)
      (user-error "Empty comment"))
    (quit-window t)
    (funcall fn body)))

(defun gh-pr-review-compose-abort ()
  "Discard the comment being composed."
  (interactive)
  (quit-window t)
  (message "Cancelled."))

;;;; Commands

(defun gh-pr-review--line-info ()
  "Return (:path :line :side) for the diff line at point, or nil."
  (let ((path (get-text-property (point) 'gh-pr-review-path))
        (line (get-text-property (point) 'gh-pr-review-line))
        (side (get-text-property (point) 'gh-pr-review-side)))
    (when (and path line)
      (list :path path :line line :side side))))

(defun gh-pr-review--section-at-point (type)
  "Return the innermost section of TYPE at or above point, or nil."
  (let ((section (magit-current-section)))
    (while (and section (not (eq (oref section type) type)))
      (setq section (oref section parent)))
    section))

(defun gh-pr-review-comment ()
  "Stage an inline comment on the diff line at point.
Off a diff line, post a PR-level comment immediately instead."
  (interactive)
  (let ((info (gh-pr-review--line-info))
        (buf (current-buffer)))
    (gh-pr-review--compose
     (if info
         (format "Inline comment on %s:%d" (plist-get info :path)
                 (plist-get info :line))
       "PR-level comment (posted immediately)")
     (lambda (body)
       (with-current-buffer buf
         (if info
             (progn
               (push (append info (list :body body)) gh-pr-review--pending)
               (gh-pr-review--render)
               (message "Comment staged — submit with S"))
           (gh-pr-review--gh
            nil "api" "--method" "POST"
            (format "/repos/%s/issues/%s/comments"
                    gh-pr-review--repo gh-pr-review--number)
            "-f" (concat "body=" body))
           (gh-pr-review-refresh)
           (message "Comment posted.")))))))

(defun gh-pr-review-reply ()
  "Reply to the review thread at point, posting immediately."
  (interactive)
  (let* ((thread (or (gh-pr-review--section-at-point 'gh-pr-review-thread)
                     (user-error "Not on a comment thread; use `c' to start one")))
         (id (oref thread value))
         (buf (current-buffer)))
    (gh-pr-review--compose
     "Reply (posted immediately)"
     (lambda (body)
       (with-current-buffer buf
         (gh-pr-review--gh
          nil "api" "--method" "POST"
          (format "/repos/%s/pulls/%s/comments/%s/replies"
                  gh-pr-review--repo gh-pr-review--number id)
          "-f" (concat "body=" body))
         (gh-pr-review-refresh)
         (message "Reply posted."))))))

(defun gh-pr-review-discard-pending ()
  "Discard the staged comment at point."
  (interactive)
  (let ((section (or (gh-pr-review--section-at-point 'gh-pr-review-pending)
                     (user-error "No staged comment at point"))))
    (setq gh-pr-review--pending (delq (oref section value) gh-pr-review--pending))
    (gh-pr-review--render)))

(defun gh-pr-review-visit-file ()
  "Open the local clone's copy of the file at point, at the diff line."
  (interactive)
  (let* ((info (or (gh-pr-review--line-info) (user-error "No file location at point")))
         (dir (or (gh-prs--repo-directory gh-pr-review--repo)
                  (user-error "No local clone of %s" gh-pr-review--repo)))
         (file (expand-file-name (plist-get info :path) dir)))
    (unless (file-exists-p file)
      (user-error "Not in the local checkout: %s" file))
    (find-file-other-window file)
    (goto-char (point-min))
    (forward-line (1- (plist-get info :line)))))

(defun gh-pr-review--submit (event)
  "Submit the staged comments as a review with EVENT."
  (let* ((body (read-string (format "%s message: " event)))
         (payload
          (json-serialize
           (list :commit_id (alist-get 'headRefOid gh-pr-review--pr)
                 :body body
                 :event event
                 :comments
                 (vconcat
                  (mapcar (lambda (p)
                            (list :path (plist-get p :path)
                                  :line (plist-get p :line)
                                  :side (plist-get p :side)
                                  :body (plist-get p :body)))
                          (reverse gh-pr-review--pending)))))))
    (gh-pr-review--gh
     payload "api" "--method" "POST"
     (format "/repos/%s/pulls/%s/reviews"
             gh-pr-review--repo gh-pr-review--number)
     "--input" "-")
    (setq gh-pr-review--pending nil)
    (gh-pr-review-refresh)
    (message "Review submitted: %s" event)))

(defun gh-pr-review-approve ()
  "Submit the review as an approval."
  (interactive)
  (gh-pr-review--submit "APPROVE"))

(defun gh-pr-review-request-changes ()
  "Submit the review requesting changes."
  (interactive)
  (gh-pr-review--submit "REQUEST_CHANGES"))

(defun gh-pr-review-submit-comment ()
  "Submit the review as comments only."
  (interactive)
  (gh-pr-review--submit "COMMENT"))

(transient-define-prefix gh-pr-review-submit ()
  "Submit the staged review."
  ["Submit review"
   ("a" "Approve" gh-pr-review-approve)
   ("r" "Request changes" gh-pr-review-request-changes)
   ("c" "Comment only" gh-pr-review-submit-comment)])

;;;; Ediff

(defun gh-pr-review--content-buffer (repo path sha label)
  "Return a buffer holding PATH of REPO at SHA, empty when it does not exist."
  (let* ((text
          (condition-case err
              (gh-pr-review--gh
               nil "api" "-H" "Accept: application/vnd.github.raw+json"
               (format "/repos/%s/contents/%s?ref=%s" repo
                       (mapconcat #'url-hexify-string (split-string path "/") "/")
                       sha))
            (user-error
             (if (string-match-p "404\\|Not Found" (error-message-string err))
                 ""
               (signal (car err) (cdr err))))))
         (mode (assoc-default path auto-mode-alist #'string-match-p))
         (buf (generate-new-buffer (format "*%s: %s*" label path))))
    (with-current-buffer buf
      (insert text)
      ;; Hooks are skipped: they assume a real file (lsp, formatters, …).
      (when (functionp mode)
        (delay-mode-hooks (funcall mode)))
      (goto-char (point-min))
      (setq buffer-read-only t))
    buf))

(defun gh-pr-review--ediff (repo number &optional default-path)
  "Ediff a changed file of REPO#NUMBER, base against head.
Prompts for the file, offering DEFAULT-PATH first."
  (require 'ediff)
  (let* ((pr (gh-prs--parse-json
              (gh-pr-review--gh nil "api" (format "/repos/%s/pulls/%s" repo number))))
         (files (gh-pr-review--api-list
                 (format "/repos/%s/pulls/%s/files?per_page=100" repo number)))
         (path (completing-read "Ediff file: "
                                (mapcar (lambda (f) (alist-get 'filename f)) files)
                                nil t nil nil default-path))
         (file (seq-find (lambda (f) (equal (alist-get 'filename f) path)) files)))
    (ediff-buffers
     (gh-pr-review--content-buffer
      repo (or (alist-get 'previous_filename file) path)
      (alist-get 'sha (alist-get 'base pr)) "base")
     (gh-pr-review--content-buffer
      repo path (alist-get 'sha (alist-get 'head pr)) "head"))))

(defun gh-pr-review-ediff ()
  "Ediff the file at point, base against head."
  (interactive)
  (gh-pr-review--ediff gh-pr-review--repo gh-pr-review--number
                       (get-text-property (point) 'gh-pr-review-path)))

;;;; Mode and entry points

(defvar-keymap gh-pr-review-mode-map
  :doc "Keymap for `gh-pr-review-mode'."
  "c" #'gh-pr-review-comment
  "r" #'gh-pr-review-reply
  "k" #'gh-pr-review-discard-pending
  "e" #'gh-pr-review-ediff
  "S" #'gh-pr-review-submit
  "RET" #'gh-pr-review-visit-file
  "g" #'gh-pr-review-refresh
  "q" #'quit-window)

(define-derived-mode gh-pr-review-mode magit-section-mode "PR-Review"
  "Major mode for reviewing a GitHub pull request."
  :group 'gh-prs
  ;; Font-lock is on for `font-lock-face', but it must not strip the `face'
  ;; properties the renderer sets.
  (setq-local font-lock-unfontify-region-function #'ignore)
  ;; The current-section overlay would hide the diff backgrounds.
  (setq-local magit-section-highlight-current nil)
  (setq-local revert-buffer-function #'gh-pr-review-refresh))

(defun gh-pr-review--open (repo number)
  "Open the review buffer for REPO#NUMBER."
  (let ((buf (get-buffer-create (format "*PR %s#%s*" repo number))))
    (with-current-buffer buf
      (unless (derived-mode-p 'gh-pr-review-mode)
        (gh-pr-review-mode))
      (setq gh-pr-review--repo repo
            gh-pr-review--number number)
      (gh-pr-review-refresh))
    (pop-to-buffer buf)))

(defun gh-prs-review-at-point ()
  "Open a review buffer, with diff and comments, for the pull request at point."
  (interactive)
  (let ((pr (gh-prs--at-point)))
    (gh-pr-review--open (gh-prs-repo pr) (gh-prs-number pr))))

(defun gh-prs-ediff-at-point ()
  "Ediff a file of the pull request at point, base against head."
  (interactive)
  (let ((pr (gh-prs--at-point)))
    (gh-pr-review--ediff (gh-prs-repo pr) (gh-prs-number pr))))

(provide 'gh-pr-review)

;;; 257-gh-pr-review.el ends here
