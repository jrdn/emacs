;;; 256-gh-prs.el --- GitHub pull request dashboard -*- lexical-binding: t -*-

;; Package-Requires: ((emacs "28.1") (magit-section "3.0") (transient "0.4.0"))

;;; Commentary:

;; A `gh dash'-style pull request dashboard rendered with magit-section.
;; Every configured section is fetched in a single asynchronous GraphQL
;; query, so the whole dashboard costs one round trip.
;;
;; Entry point: `gh-prs'.  RET opens the pull request at point in the
;; browser; other actions open it as a forge topic, a review buffer (diff
;; plus comments), an ediff, a local checkout, or a new worktree.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'url-parse)

;; magit-section/transient are deps of magit (declared in 250-git.el).
;; elpaca autoloads provide the feature without defining classes — force-load if needed.
(unless (cl-find-class 'magit-section)
  (if (locate-library "magit-section")
      (load "magit-section" nil t)
    (let ((f (or load-file-name buffer-file-name)))
      (add-hook 'after-init-hook (lambda () (load f nil t)) t))
    (signal (quote jrdn-config-deferred)
            (list "deferred: magit-section not yet installed"))))
(unless (fboundp 'transient-define-prefix)
  (load "transient" nil t))

(declare-function forge-get-repository "forge-repo" (demand &optional remote x))
(declare-function forge-get-pullreq "forge-pullreq" (repo &optional number))
(declare-function forge-topic-setup-buffer "forge-topic" (topic))
(declare-function forge--pull-topic "forge-commands" (repo topic))
(declare-function magit-status-setup-buffer "magit-status"
                  (&optional directory))
(declare-function magit-worktree-checkout "magit-worktree"
                  (directory commit))
(declare-function magit--read-worktree-directory "magit-worktree"
                  (rev))
(declare-function magit-list-repos "magit-repos" ())
(declare-function gh-prs-review-at-point "257-gh-pr-review" ())
(declare-function gh-prs-ediff-at-point "257-gh-pr-review" ())
(declare-function magit-git-string "magit-git" (&rest args))

;;;; Customization

(defgroup gh-prs nil
  "GitHub pull request dashboard."
  :group 'tools
  :prefix "gh-prs-")

(defcustom gh-prs-executable "gh"
  "Path to the gh executable."
  :type 'string
  :group 'gh-prs)

(defcustom gh-prs-sections
  '(("Assigned" . "is:open assignee:@me")
    ("Needs My Review" . "is:open review-requested:@me")
    ("My Pull Requests" . "is:open author:@me")
    ("Involved" . "is:open involves:@me -author:@me"))
  "Dashboard sections as (TITLE . SEARCH-FILTER) pairs.
SEARCH-FILTER uses GitHub search syntax.  `is:pr' and a sort key are
appended automatically when absent."
  :type '(alist :key-type string :value-type string)
  :group 'gh-prs)

(defcustom gh-prs-limit 30
  "Maximum number of pull requests to fetch per section."
  :type 'integer
  :group 'gh-prs)

(defcustom gh-prs-repo-column-max 24
  "Maximum width of the repository column."
  :type 'integer
  :group 'gh-prs)

(defcustom gh-prs-author-column-max 14
  "Maximum width of the author column."
  :type 'integer
  :group 'gh-prs)

(defcustom gh-prs-forge-pull-timeout 10
  "Seconds to wait for forge to pull a topic before falling back to the browser.
A pull request the dashboard lists is usually newer than anything in
forge\='s local database, so opening one pulls it on demand."
  :type 'number
  :group 'gh-prs)

(defcustom gh-prs-merge-method "squash"
  "Method `gh-prs-merge-at-point' merges with."
  :type '(choice (const "squash") (const "merge") (const "rebase"))
  :group 'gh-prs)

;;;; Faces

;; Section headings cycle through these accents in configured order, so the
;; first section reads as the most urgent one.

(defface gh-prs-section-1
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
  "First section heading."
  :group 'gh-prs)

(defface gh-prs-section-2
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
  "Second section heading."
  :group 'gh-prs)

(defface gh-prs-section-3
  '((((class color) (background dark))
     :weight bold
     :extend t
     :foreground "#8ee6d0"
     :background "#10302c"
     :box (:line-width (1 . -1) :color "#2f6f63"))
    (((class color) (background light))
     :weight bold
     :extend t
     :foreground "#04635a"
     :background "#d4f5ee"
     :box (:line-width (1 . -1) :color "#6fc4b4"))
    (t :inherit success :weight bold))
  "Third section heading."
  :group 'gh-prs)

(defface gh-prs-section-4
  '((((class color) (background dark))
     :weight bold
     :extend t
     :foreground "#d7bbff"
     :background "#2a1f3d"
     :box (:line-width (1 . -1) :color "#5f4a8a"))
    (((class color) (background light))
     :weight bold
     :extend t
     :foreground "#5b21b6"
     :background "#ede9fe"
     :box (:line-width (1 . -1) :color "#b09ce0"))
    (t :inherit shadow :weight bold))
  "Fourth section heading."
  :group 'gh-prs)

(defconst gh-prs--section-faces
  [gh-prs-section-1
   gh-prs-section-2 gh-prs-section-3 gh-prs-section-4]
  "Section heading accents, cycled by position.")

(defface gh-prs-repo '((t :inherit font-lock-type-face))
  "Repository column."
  :group 'gh-prs)

(defface gh-prs-number
  '((((class color) (background dark)) :foreground "#a3a3c2")
    (((class color) (background light)) :foreground "#6b6b8a")
    (t :inherit magit-hash))
  "Pull request number."
  :group 'gh-prs)

(defface gh-prs-draft
  '((((class color) (background dark))
     :foreground "#cbd5e1"
     :background "#334155")
    (((class color) (background light))
     :foreground "#334155"
     :background "#e2e8f0")
    (t :inherit shadow :slant italic))
  "Draft badge."
  :group 'gh-prs)

(defface gh-prs-author '((t :inherit font-lock-keyword-face))
  "Author column."
  :group 'gh-prs)

(defface gh-prs-additions
  '((((class color) (background dark)) :foreground "#6fbf73")
    (((class color) (background light)) :foreground "#1a7f37")
    (t :inherit diff-added))
  "Added line count."
  :group 'gh-prs)

(defface gh-prs-deletions
  '((((class color) (background dark)) :foreground "#e0797f")
    (((class color) (background light)) :foreground "#b42318")
    (t :inherit diff-removed))
  "Removed line count."
  :group 'gh-prs)

(defface gh-prs-stale
  '((((class color) (background dark)) :foreground "#e0a458")
    (((class color) (background light)) :foreground "#9a6700")
    (t :inherit warning))
  "Age of a pull request untouched for a week or more."
  :group 'gh-prs)

(defface gh-prs-check-success
  '((((class color) (background dark))
     :foreground "#7fd88f"
     :weight bold)
    (((class color) (background light))
     :foreground "#1a7f37"
     :weight bold)
    (t :inherit success :weight bold))
  "Passing status checks."
  :group 'gh-prs)

(defface gh-prs-check-failure
  '((((class color) (background dark))
     :foreground "#ff9f9f"
     :background "#3a1a1a"
     :weight bold)
    (((class color) (background light))
     :foreground "#b42318"
     :background "#fde8e8"
     :weight bold)
    (t :inherit error :weight bold))
  "Failing status checks.  Tinted so failures carry across a long list."
  :group 'gh-prs)

(defface gh-prs-check-pending
  '((((class color) (background dark))
     :foreground "#ffd27f"
     :weight bold)
    (((class color) (background light))
     :foreground "#9a6700"
     :weight bold)
    (t :inherit warning :weight bold))
  "Running status checks."
  :group 'gh-prs)

(defface gh-prs-review-approved '((t :inherit gh-prs-check-success))
  "Approved review decision."
  :group 'gh-prs)

(defface gh-prs-review-changes
  '((((class color) (background dark))
     :foreground "#ff9f9f"
     :weight bold)
    (((class color) (background light))
     :foreground "#b42318"
     :weight bold)
    (t :inherit error :weight bold))
  "Changes requested."
  :group 'gh-prs)

(defface gh-prs-review-required
  '((((class color) (background dark)) :foreground "#8ab4f8")
    (((class color) (background light)) :foreground "#1a56db")
    (t :inherit link))
  "Awaiting review."
  :group 'gh-prs)

;;;; GraphQL

(defconst gh-prs--fragment
  "fragment prFields on PullRequest {
  number title url isDraft updatedAt
  additions deletions
  headRefName reviewDecision
  author { login }
  repository { nameWithOwner }
  commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
}"
  "GraphQL fragment describing the fields each row renders.")

(defun gh-prs--normalize-filter (filter)
  "Return FILTER with `is:pr' and a sort key applied when absent."
  (concat
   filter
   (unless (string-match-p "\\_<is:pr\\_>" filter)
     " is:pr")
   (unless (string-match-p "\\_<sort:" filter)
     " sort:updated-desc")))

(defun gh-prs--build-query (count)
  "Return a GraphQL query aliasing COUNT searches as s0..sN."
  (let ((indices (number-sequence 0 (1- count))))
    (concat
     (format
      "query($n: Int!, %s) {\n%s\n}\n"
      (mapconcat (lambda (i) (format "$q%d: String!" i)) indices ", ")
      (mapconcat
       (lambda (i)
         (format
          "  s%d: search(query: $q%d, type: ISSUE, first: $n) { nodes { ...prFields } }"
          i i))
       indices
       "\n"))
     gh-prs--fragment)))

(defun gh-prs--gh-args (sections)
  "Return the gh argument list fetching SECTIONS in one query."
  (append
   (list
    "api" "graphql" "-f"
    (format "query=%s"
            (gh-prs--build-query (length sections)))
    "-F" (format "n=%d" gh-prs-limit))
   (apply #'append
          (seq-map-indexed
           (lambda (pair index)
             (list
              "-f"
              (format "q%d=%s"
                      index (gh-prs--normalize-filter (cdr pair)))))
           sections))))

(defun gh-prs--parse-json (raw)
  "Parse RAW JSON, signalling a `user-error' on malformed output."
  (condition-case err
      (json-parse-string raw
                         :object-type 'alist
                         :array-type 'list
                         :null-object nil
                         :false-object nil)
    (json-parse-error
     (user-error "gh-prs: JSON parse error: %s"
                 (error-message-string err)))))

(defun gh-prs--extract-sections (response sections)
  "Pair each entry of SECTIONS with its pull requests from RESPONSE."
  (let ((data (alist-get 'data response)))
    (seq-map-indexed
     (lambda (pair index)
       (cons
        (car pair)
        ;; A search alias can return non-PullRequest nodes, which the
        ;; fragment leaves empty; those have no number.
        (seq-filter
         (lambda (pr) (alist-get 'number pr))
         (alist-get
          'nodes (alist-get (intern (format "s%d" index)) data)))))
     sections)))

(defun gh-prs--fetch (sections callback)
  "Fetch SECTIONS asynchronously and call CALLBACK with the paired result.
CALLBACK receives nil and an error string as a second argument on failure."
  (let ((buf (generate-new-buffer " *gh-prs-output*")))
    (make-process
     :name "gh-prs"
     :buffer buf
     :command (cons gh-prs-executable (gh-prs--gh-args sections))
     :noquery t
     :connection-type 'pipe
     :sentinel
     (lambda (proc _event)
       (when (memq (process-status proc) '(exit signal))
         (let ((exit-code (process-exit-status proc))
               (raw
                (with-current-buffer (process-buffer proc)
                  (string-trim (buffer-string)))))
           (kill-buffer (process-buffer proc))
           (if (zerop exit-code)
               (condition-case err
                   (funcall callback
                            (gh-prs--extract-sections
                             (gh-prs--parse-json raw) sections)
                            nil)
                 (user-error
                  (funcall callback nil (error-message-string err))))
             (funcall callback
                      nil
                      (format "gh exited %d: %s"
                              exit-code
                              raw)))))))))

;;;; Accessors

(defun gh-prs-number (pr)
  (alist-get 'number pr))
(defun gh-prs-title (pr)
  (or (alist-get 'title pr) ""))
(defun gh-prs-url (pr)
  (alist-get 'url pr))
(defun gh-prs-draft-p (pr)
  (eq (alist-get 'isDraft pr) t))
(defun gh-prs-author (pr)
  (or (alist-get 'login (alist-get 'author pr)) "ghost"))
(defun gh-prs-repo (pr)
  (alist-get 'nameWithOwner (alist-get 'repository pr)))
(defun gh-prs-head-ref (pr)
  (alist-get 'headRefName pr))
(defun gh-prs-review-decision (pr)
  (alist-get 'reviewDecision pr))

(defun gh-prs-check-state (pr)
  "Return the status check rollup state of PR's last commit, or nil."
  (alist-get
   'state
   (alist-get
    'statusCheckRollup
    (alist-get
     'commit (car (alist-get 'nodes (alist-get 'commits pr)))))))

;;;; Formatting

(defun gh-prs--fit (string width)
  "Truncate or pad STRING to exactly WIDTH columns."
  (let ((s (or string "")))
    (truncate-string-to-width s width 0 ?\s "…")))

(defun gh-prs--age (timestamp)
  "Return a compact relative age for ISO-8601 TIMESTAMP."
  (if (not timestamp)
      ""
    (let* ((seconds
            (float-time
             (time-subtract
              (current-time)
              (encode-time (parse-time-string timestamp)))))
           (minutes (/ seconds 60))
           (hours (/ minutes 60))
           (days (/ hours 24)))
      (cond
       ((< minutes 60)
        (format "%dm" (max 0 (floor minutes))))
       ((< hours 24)
        (format "%dh" (floor hours)))
       ((< days 7)
        (format "%dd" (floor days)))
       ((< days 365)
        (format "%dw" (floor (/ days 7))))
       (t
        (format "%dy" (floor (/ days 365))))))))

(defun gh-prs--badge (text face)
  "Return TEXT propertized with FACE for both font-lock and overlays."
  (propertize text 'face face 'font-lock-face face))

(defun gh-prs--check-glyph (pr)
  "Return a propertized status check glyph for PR."
  (pcase (gh-prs-check-state pr)
    ("SUCCESS" (gh-prs--badge "✔" 'gh-prs-check-success))
    ((or "FAILURE" "ERROR") (gh-prs--badge "✖" 'gh-prs-check-failure))
    ((or "PENDING" "EXPECTED")
     (gh-prs--badge "◐" 'gh-prs-check-pending))
    (_ (gh-prs--badge "·" 'shadow))))

(defun gh-prs--review-glyph (pr)
  "Return a propertized review decision glyph for PR."
  (pcase (gh-prs-review-decision pr)
    ("APPROVED" (gh-prs--badge "✓" 'gh-prs-review-approved))
    ("CHANGES_REQUESTED" (gh-prs--badge "✗" 'gh-prs-review-changes))
    ("REVIEW_REQUIRED" (gh-prs--badge "◇" 'gh-prs-review-required))
    (_ (gh-prs--badge "·" 'shadow))))

(defun gh-prs--age-face (timestamp)
  "Return the face for TIMESTAMP, flagging pull requests idle for a week."
  (if (and timestamp
           (> (float-time
               (time-subtract
                (current-time)
                (encode-time (parse-time-string timestamp))))
              (* 7 86400)))
      'gh-prs-stale
    'shadow))

(defconst gh-prs--row-overhead
  ;; 2 indent + check + space + review + 6 column separators of 2 + 4 age.
  (+ 2 1 1 1 (* 6 2) 4)
  "Columns a row spends on everything but its variable-width columns.")

(defun gh-prs--available-width ()
  "Return the width available for a dashboard row."
  (if-let* ((window (get-buffer-window (current-buffer))))
      (window-body-width window)
    (frame-width)))

(defun gh-prs--layout (prs)
  "Return column widths sized to PRS and the current window width."
  (let ((repo 0)
        (number 0)
        (author 0)
        (churn 0))
    (dolist (pr prs)
      (setq repo (max repo (length (or (gh-prs-repo pr) ""))))
      (setq number
            (max number (length (format "#%s" (gh-prs-number pr)))))
      (setq author (max author (1+ (length (gh-prs-author pr)))))
      (setq churn
            (max churn
                 (length
                  (format "+%s -%s"
                          (alist-get 'additions pr)
                          (alist-get 'deletions pr))))))
    (setq repo (min repo gh-prs-repo-column-max))
    (setq author (min author gh-prs-author-column-max))
    (list
     (cons 'repo repo)
     (cons 'number number)
     (cons 'author author)
     (cons 'churn churn)
     ;; Whatever the fixed columns, their separators and the age leave over.
     (cons
      'title
      (max 20
           (- (gh-prs--available-width) gh-prs--row-overhead
              repo
              number
              author
              churn))))))

(defun gh-prs--format-row (pr layout)
  "Return the rendered row for PR under LAYOUT."
  (concat
   "  " (gh-prs--check-glyph pr) " " (gh-prs--review-glyph pr) "  "
   (propertize (gh-prs--fit (gh-prs-repo pr) (alist-get 'repo layout))
               'face
               'gh-prs-repo)
   "  "
   (propertize (gh-prs--fit
                (format "#%s" (gh-prs-number pr))
                (alist-get 'number layout))
               'face
               (if (gh-prs-draft-p pr)
                   'gh-prs-draft
                 'gh-prs-number))
   "  "
   (gh-prs--fit
    (concat
     (when (gh-prs-draft-p pr)
       (concat (gh-prs--badge " DRAFT " 'gh-prs-draft) " "))
     (gh-prs-title pr))
    (alist-get 'title layout))
   "  "
   (propertize (gh-prs--fit
                (concat "@" (gh-prs-author pr))
                (alist-get 'author layout))
               'face 'gh-prs-author)
   "  "
   (gh-prs--fit
    (concat
     (propertize (format "+%s" (alist-get 'additions pr))
                 'face 'gh-prs-additions)
     " "
     (propertize (format "-%s" (alist-get 'deletions pr))
                 'face 'gh-prs-deletions))
    (alist-get 'churn layout))
   "  "
   (let ((updated (alist-get 'updatedAt pr)))
     (gh-prs--badge
      (format "%4s" (gh-prs--age updated))
      (gh-prs--age-face updated)))))

;;;; Rendering

(defvar-local gh-prs--sections nil
  "Section data last rendered, as (TITLE . PULL-REQUESTS) pairs.")

(defvar-local gh-prs--refresh-point nil
  "Saved point, restored after an asynchronous refresh.")

(defun gh-prs--section-face (index)
  "Return the accent face for the section at INDEX."
  (aref
   gh-prs--section-faces (mod index (length gh-prs--section-faces))))

(defun gh-prs--format-section-heading (title count index)
  "Return a full-width accent band for TITLE with COUNT, accented by INDEX."
  (gh-prs--badge
   (gh-prs--fit
    (format " %s (%d)" title count)
    (max 1 (1- (gh-prs--available-width))))
   (gh-prs--section-face index)))

(defun gh-prs--insert-section (title prs layout index)
  "Insert a collapsible section for TITLE with PRS, using LAYOUT.
INDEX selects the heading accent."
  (magit-insert-section
   (gh-prs-group title)
   (magit-insert-heading
    (gh-prs--format-section-heading title (length prs) index))
   (if prs
       (dolist (pr prs)
         (magit-insert-section
          (gh-prs-pr pr)
          (magit-insert-heading (gh-prs--format-row pr layout))))
     (insert (propertize "  No pull requests.\n" 'face 'shadow)))
   (insert "\n")))

(defun gh-prs--render (buf sections)
  "Render SECTIONS into BUF."
  (when (buffer-live-p buf)
    (with-current-buffer buf
      (let ((inhibit-read-only t)
            (layout
             (gh-prs--layout
              (seq-mapcat #'cdr (copy-sequence sections)))))
        (setq gh-prs--sections sections)
        (erase-buffer)
        (magit-insert-section
         (gh-prs-root)
         (insert
          (propertize "GitHub Pull Requests" 'face 'bold) "\n\n")
         (seq-do-indexed
          (lambda (section index)
            (gh-prs--insert-section
             (car section) (cdr section) layout index))
          sections))
        (goto-char
         (min (or gh-prs--refresh-point (point-min)) (point-max)))
        (setq gh-prs--refresh-point nil)))))

;;;; Pull request at point

(defun gh-prs--at-point ()
  "Return the pull request alist at point, or signal."
  (let ((section (magit-current-section)))
    (while (and section (not (eq (oref section type) 'gh-prs-pr)))
      (setq section (oref section parent)))
    (unless section
      (user-error "No pull request at point"))
    (oref section value)))

;;;; Local repository resolution

(defvar gh-prs--repo-directories (make-hash-table :test 'equal)
  "Cache mapping \"owner/name\" to a local clone directory.")

(defun gh-prs--origin-matches-p (directory name-with-owner)
  "Return non-nil when DIRECTORY's origin remote points at NAME-WITH-OWNER."
  (when-let* ((url
               (let ((default-directory directory))
                 (magit-git-string "remote" "get-url" "origin"))))
    (string-match-p (regexp-quote name-with-owner) url)))

(defun gh-prs--repo-directory (name-with-owner)
  "Return a local clone of NAME-WITH-OWNER from `magit-repository-directories'."
  (or
   (gethash name-with-owner gh-prs--repo-directories)
   (let*
       ((name (file-name-nondirectory name-with-owner))
        ;; Check directories whose basename matches the repository name
        ;; first; a full scan calls git once per known repository.
        (candidates
         (seq-sort-by
          (lambda (dir)
            (if (equal
                 (file-name-nondirectory
                  (directory-file-name dir))
                 name)
                0
              1))
          #'< (magit-list-repos)))
        (match
         (seq-find
          (lambda (dir)
            (gh-prs--origin-matches-p dir name-with-owner))
          candidates)))
     (when match
       (puthash name-with-owner match gh-prs--repo-directories))
     match)))

(defun gh-prs--repo-directory-or-error (pr)
  "Return a local clone for PR, signalling when none is known."
  (let ((repo (gh-prs-repo pr)))
    (or (gh-prs--repo-directory repo)
        (user-error
         "No local clone of %s under `magit-repository-directories'"
         repo))))

;;;; Commands

(defun gh-prs--forge-repository (pr)
  "Return the forge repository tracking PR, or nil when forge does not."
  (when (require 'forge nil t)
    (pcase-let ((`(,owner ,name) (split-string (gh-prs-repo pr) "/"))
                (host (url-host (url-generic-parse-url (gh-prs-url pr)))))
      (ignore-errors
        (forge-get-repository (list host owner name) nil :tracked?)))))

(defun gh-prs--browse-instead (pr reason)
  "Open PR in the browser, explaining REASON."
  (message "%s — opening %s#%s in browser"
           reason (gh-prs-repo pr) (gh-prs-number pr))
  (browse-url (gh-prs-url pr)))

(defun gh-prs--forge-pull-then-visit (repo pr)
  "Pull PR into forge\='s database via REPO, then open its topic buffer.
`forge--pull-topic' is asynchronous and offers no completion callback,
so wait for the topic to land, giving up after
`gh-prs-forge-pull-timeout' seconds."
  (let ((number (gh-prs-number pr))
        (deadline (time-add (current-time) gh-prs-forge-pull-timeout))
        timer)
    (message "Pulling %s#%s into forge…" (gh-prs-repo pr) number)
    ;; A missing token is signalled here; a failed request is not, and
    ;; falls to the deadline below.
    (when (condition-case err
              (progn (forge--pull-topic repo number) t)
            (error
             (gh-prs--browse-instead
              pr (format "forge: %s" (error-message-string err)))
             nil))
      (setq timer
            (run-with-timer
             0.3 0.3
             (lambda ()
               (cond
                ((forge-get-pullreq repo number)
                 (cancel-timer timer)
                 (forge-topic-setup-buffer (forge-get-pullreq repo number)))
                ((time-less-p deadline (current-time))
                 (cancel-timer timer)
                 (gh-prs--browse-instead
                  pr "forge did not pull it in time")))))))))

(defun gh-prs-visit-at-point ()
  "Open the pull request at point in a forge topic buffer.
Pull requests missing from forge\='s database are pulled on demand.
Repositories forge does not track open in the browser instead."
  (interactive)
  (let* ((pr (gh-prs--at-point))
         (repo (gh-prs--forge-repository pr)))
    (cond
     ((null repo)
      (gh-prs--browse-instead
       pr
       (format "forge does not track %s (M-x forge-add-repository)"
               (gh-prs-repo pr))))
     ((forge-get-pullreq repo (gh-prs-number pr))
      (forge-topic-setup-buffer (forge-get-pullreq repo (gh-prs-number pr))))
     (t (gh-prs--forge-pull-then-visit repo pr)))))

(defun gh-prs-browse-at-point ()
  "Open the pull request at point in the browser."
  (interactive)
  (browse-url (gh-prs-url (gh-prs--at-point))))

(defun gh-prs-copy-url-at-point ()
  "Copy the URL of the pull request at point."
  (interactive)
  (let ((url (gh-prs-url (gh-prs--at-point))))
    (kill-new url)
    (message "%s" url)))

(defun gh-prs-magit-at-point ()
  "Open `magit-status' for the local clone of the pull request at point."
  (interactive)
  (magit-status-setup-buffer
   (gh-prs--repo-directory-or-error (gh-prs--at-point))))

(defun gh-prs-checkout-at-point ()
  "Check out the pull request at point in its local clone."
  (interactive)
  (let* ((pr (gh-prs--at-point))
         (directory (gh-prs--repo-directory-or-error pr))
         (default-directory directory))
    (if (zerop
         (call-process gh-prs-executable
                       nil
                       nil
                       nil
                       "pr"
                       "checkout"
                       (number-to-string (gh-prs-number pr))))
        (magit-status-setup-buffer directory)
      (user-error "gh pr checkout failed in %s" directory))))

(defun gh-prs-worktree-at-point ()
  "Create a worktree for the pull request at point.
The head is fetched as a local branch first, so pull requests from
forks work the same as ones from branches of the repository itself."
  (interactive)
  (let* ((pr (gh-prs--at-point))
         (number (gh-prs-number pr))
         (branch (format "pr-%s-%s" number (gh-prs-head-ref pr)))
         (default-directory (gh-prs--repo-directory-or-error pr)))
    (unless (zerop
             (call-process gh-prs-executable
                           nil nil nil "api"
                           (format "/repos/%s/pulls/%s"
                                   (gh-prs-repo pr)
                                   number)
                           "--silent"))
      (user-error "Cannot reach %s#%s" (gh-prs-repo pr) number))
    (unless (zerop
             (call-process "git"
                           nil
                           nil
                           nil
                           "fetch"
                           "origin"
                           (format "pull/%s/head:%s" number branch)))
      (user-error "Failed to fetch pull/%s/head" number))
    (magit-worktree-checkout
     (magit--read-worktree-directory branch) branch)))

(defun gh-prs-merge-at-point ()
  "Merge the pull request at point after confirming.
Uses `gh-prs-merge-method'.  With a prefix argument, prompt for the method."
  (interactive)
  (let* ((pr (gh-prs--at-point))
         (method
          (if current-prefix-arg
              (completing-read "Merge method: "
                               '("squash" "merge" "rebase") nil t)
            gh-prs-merge-method))
         (label (format "%s#%s" (gh-prs-repo pr) (gh-prs-number pr)))
         (buf (current-buffer)))
    (when (y-or-n-p (format "%s-merge %s \"%s\"? "
                            method label (gh-prs-title pr)))
      (let ((out (generate-new-buffer " *gh-prs-merge*")))
        (if (zerop
             (call-process gh-prs-executable nil out nil
                           "pr" "merge"
                           (number-to-string (gh-prs-number pr))
                           "--repo" (gh-prs-repo pr)
                           (concat "--" method)))
            (progn
              (kill-buffer out)
              (message "Merged %s" label)
              (with-current-buffer buf (gh-prs-refresh)))
          (user-error "Merge of %s failed: %s" label
                      (prog1 (with-current-buffer out
                               (string-trim (buffer-string)))
                        (kill-buffer out))))))))

(defun gh-prs-refresh (&optional _ignore-auto _noconfirm)
  "Re-fetch every section and re-render the dashboard."
  (interactive)
  (let ((buf (current-buffer)))
    (setq gh-prs--refresh-point (point))
    (let ((inhibit-read-only t))
      (erase-buffer)
      (insert (propertize "Loading…\n" 'face 'shadow)))
    (gh-prs--fetch
     gh-prs-sections
     (lambda (sections error)
       (if error
           (when (buffer-live-p buf)
             (with-current-buffer buf
               (let ((inhibit-read-only t))
                 (erase-buffer)
                 (insert (propertize error 'face 'error) "\n"))))
         (gh-prs--render buf sections))))))

;;;; Mode

(transient-define-prefix
 gh-prs-dispatch () "Pull request dashboard actions."
 ["Open"
  ("o" "Browser (RET)" gh-prs-browse-at-point)
  ("f" "Forge topic" gh-prs-visit-at-point)
  ("d" "Review diff + comments" gh-prs-review-at-point)
  ("e" "Ediff a file" gh-prs-ediff-at-point)
  ("y" "Copy URL" gh-prs-copy-url-at-point)]
 ["Act"
  ("M" "Merge" gh-prs-merge-at-point)]
 ["Local"
  ("m" "Magit status" gh-prs-magit-at-point)
  ("c" "Checkout" gh-prs-checkout-at-point)
  ("w" "New worktree" gh-prs-worktree-at-point)]
 ["Dashboard"
  ("g" "Refresh" gh-prs-refresh)
  ("q" "Quit" quit-window)])

(defvar-keymap gh-prs-mode-map
  :doc
  "Keymap for `gh-prs-mode'."
  "RET"
  #'gh-prs-browse-at-point
  "o"
  #'gh-prs-browse-at-point
  "f"
  #'gh-prs-visit-at-point
  "d"
  #'gh-prs-review-at-point
  "e"
  #'gh-prs-ediff-at-point
  "y"
  #'gh-prs-copy-url-at-point
  "m"
  #'gh-prs-magit-at-point
  "c"
  #'gh-prs-checkout-at-point
  "w"
  #'gh-prs-worktree-at-point
  "M"
  #'gh-prs-merge-at-point
  "g"
  #'gh-prs-refresh
  "q"
  #'quit-window
  "?"
  #'gh-prs-dispatch)

(define-derived-mode
 gh-prs-mode
 magit-section-mode
 "GH PRs"
 "Major mode for the GitHub pull request dashboard."
 :group
 'gh-prs
 (setq-local revert-buffer-function #'gh-prs-refresh))

;;;###autoload
(defun gh-prs ()
  "Open the GitHub pull request dashboard."
  (interactive)
  (let ((buf (get-buffer-create "*GitHub PRs*")))
    (with-current-buffer buf
      (unless (derived-mode-p 'gh-prs-mode)
        (gh-prs-mode))
      (gh-prs-refresh))
    (pop-to-buffer buf)))

(provide 'gh-prs)

;;; 256-gh-prs.el ends here
