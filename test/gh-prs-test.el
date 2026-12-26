;;; gh-prs-test.el --- ERT tests for 256-gh-prs.el -*- lexical-binding: t -*-

;;; Commentary:

;; Run with (from repo root):
;;   emacs --batch \
;;     -L ~/.emacs.d/elpaca/builds/magit-section \
;;     -L ~/.emacs.d/elpaca/builds/transient \
;;     -L ~/.emacs.d/elpaca/builds/compat \
;;     -L ~/.emacs.d/elpaca/builds/dash \
;;     -L ~/.emacs.d/elpaca/builds/llama \
;;     -L ~/.emacs.d/elpaca/builds/cond-let \
;;     -l ert -l test/gh-prs-test.el \
;;     -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'magit-section)
(let ((src-dir
       (expand-file-name
        "../src"
        (file-name-directory (or load-file-name buffer-file-name)))))
  (add-to-list 'load-path src-dir)
  (load (expand-file-name "256-gh-prs.el" src-dir)))

(defun gh-prs-test--pr (&rest overrides)
  "Return a sample pull request alist, with OVERRIDES applied."
  (append
   overrides
   '((number . 42)
     (title . "Fix the widget")
     (url . "https://github.com/acme/tools/pull/42")
     (isDraft . nil)
     (updatedAt . "2026-09-22T12:00:00Z")
     (additions . 10)
     (deletions . 3)
     (headRefName . "fix-widget")
     (reviewDecision . "APPROVED")
     (author (login . "alice"))
     (repository (nameWithOwner . "acme/tools"))
     (commits
      (nodes ((commit (statusCheckRollup (state . "SUCCESS")))))))))

;;;; Search filters

(ert-deftest gh-prs-normalize-filter/appends-defaults ()
  (should (equal (gh-prs--normalize-filter "is:open author:@me")
                 "is:open author:@me is:pr sort:updated-desc")))

(ert-deftest gh-prs-normalize-filter/respects-existing-keys ()
  "An explicit is:pr or sort: is never duplicated."
  (should (equal (gh-prs--normalize-filter "is:pr is:open sort:created-asc")
                 "is:pr is:open sort:created-asc")))

;;;; Query construction

(ert-deftest gh-prs-build-query/aliases-every-section ()
  (let ((query (gh-prs--build-query 3)))
    (should (string-match-p "\\$q0: String!, \\$q1: String!, \\$q2: String!"
                            query))
    (dolist (alias '("s0: search(query: $q0"
                     "s1: search(query: $q1"
                     "s2: search(query: $q2"))
      (should (string-search alias query)))
    (should (string-search "fragment prFields on PullRequest" query))))

(ert-deftest gh-prs-gh-args/pairs-each-filter-with-its-own-index ()
  "Filters must line up with the alias that reads them."
  (let ((args
         (gh-prs--gh-args
          '(("First" . "is:open author:@me")
            ("Second" . "is:open review-requested:@me")))))
    (should (member "q0=is:open author:@me is:pr sort:updated-desc" args))
    (should (member "q1=is:open review-requested:@me is:pr sort:updated-desc"
                    args))
    (should (member (format "n=%d" gh-prs-limit) args))))

;;;; Response handling

(ert-deftest gh-prs-extract-sections/pairs-aliases-with-titles ()
  (let* ((response
          `((data
             (s0 (nodes ,(gh-prs-test--pr '(number . 1))))
             (s1 (nodes ,(gh-prs-test--pr '(number . 2))
                        ,(gh-prs-test--pr '(number . 3)))))))
         (result
          (gh-prs--extract-sections
           response
           '(("First" . "f0") ("Second" . "f1")))))
    (should (equal (mapcar #'car result) '("First" "Second")))
    (should (equal (mapcar (lambda (s) (length (cdr s))) result) '(1 2)))
    (should (equal (gh-prs-number (car (cdr (car result)))) 1))))

(ert-deftest gh-prs-extract-sections/drops-non-pull-request-nodes ()
  "`type: ISSUE' searches can return nodes the PR fragment leaves empty."
  (let ((result
         (gh-prs--extract-sections
          `((data (s0 (nodes ,(gh-prs-test--pr) nil))))
          '(("Only" . "f0")))))
    (should (equal (length (cdr (car result))) 1))))

;;;; Accessors

(ert-deftest gh-prs-accessors/read-nested-fields ()
  (let ((pr (gh-prs-test--pr)))
    (should (equal (gh-prs-repo pr) "acme/tools"))
    (should (equal (gh-prs-author pr) "alice"))
    (should (equal (gh-prs-check-state pr) "SUCCESS"))
    (should (equal (gh-prs-head-ref pr) "fix-widget"))
    (should-not (gh-prs-draft-p pr))))

(ert-deftest gh-prs-accessors/tolerate-missing-fields ()
  "Deleted authors and PRs with no checks must not break rendering."
  (let ((pr '((number . 1) (title . "x"))))
    (should (equal (gh-prs-author pr) "ghost"))
    (should-not (gh-prs-check-state pr))))

;;;; Formatting

(ert-deftest gh-prs-age/formats-each-magnitude ()
  (cl-flet ((age (seconds)
              (gh-prs--age
               (format-time-string "%Y-%m-%dT%H:%M:%SZ"
                                   (time-subtract (current-time) seconds)
                                   t))))
    (should (equal (age 300) "5m"))
    (should (equal (age (* 3 3600)) "3h"))
    (should (equal (age (* 2 86400)) "2d"))
    (should (equal (age (* 21 86400)) "3w"))))

(ert-deftest gh-prs-format-row/columns-align-across-rows ()
  "Rows of differing content must share a column layout."
  (let* ((prs
          (list
           (gh-prs-test--pr '(number . 7) '(repository (nameWithOwner . "a/b")))
           (gh-prs-test--pr '(number . 1234)
                            '(author (login . "a-very-long-username")))))
         (layout (gh-prs--layout prs))
         (rows
          (mapcar (lambda (pr)
                    (substring-no-properties (gh-prs--format-row pr layout)))
                  prs)))
    (should (equal (length (nth 0 rows)) (length (nth 1 rows))))
    ;; The long author is truncated to the configured maximum.
    (should (<= (alist-get 'author layout) gh-prs-author-column-max))))

(ert-deftest gh-prs-format-row/fits-the-available-width ()
  "Rows must not exceed the window body, or every row wraps."
  (dolist (width '(100 140 200))
    (cl-letf (((symbol-function 'gh-prs--available-width) (lambda () width)))
      (let* ((prs (list (gh-prs-test--pr)
                        (gh-prs-test--pr '(additions . 12345)
                                         '(deletions . 6789))))
             (layout (gh-prs--layout prs)))
        (dolist (pr prs)
          (should (<= (string-width
                       (substring-no-properties
                        (gh-prs--format-row pr layout)))
                      width)))))))

(ert-deftest gh-prs-section-heading/cycles-accents-and-spans-the-width ()
  (cl-letf (((symbol-function 'gh-prs--available-width) (lambda () 100)))
    (let ((heading (gh-prs--format-section-heading "Needs My Review" 3 0)))
      (should (string-search "Needs My Review (3)"
                             (substring-no-properties heading)))
      ;; Padded to the window so the accent reads as a band.
      (should (equal (string-width (substring-no-properties heading)) 99))
      (should (equal (get-text-property 0 'face heading) 'gh-prs-section-1))))
  ;; Accents cycle, and wrap past the end of the palette.
  (should (equal (gh-prs--section-face 1) 'gh-prs-section-2))
  (should (equal (gh-prs--section-face 4) 'gh-prs-section-1)))

(ert-deftest gh-prs-glyphs/carry-a-face-per-state ()
  (cl-flet ((face-of (s) (get-text-property 0 'face s)))
    (should (equal (face-of (gh-prs--check-glyph (gh-prs-test--pr)))
                   'gh-prs-check-success))
    (should (equal (face-of
                    (gh-prs--check-glyph
                     (gh-prs-test--pr
                      '(commits (nodes ((commit (statusCheckRollup
                                                 (state . "FAILURE")))))))))
                   'gh-prs-check-failure))
    (should (equal (face-of (gh-prs--review-glyph (gh-prs-test--pr)))
                   'gh-prs-review-approved))
    (should (equal (face-of
                    (gh-prs--review-glyph
                     (gh-prs-test--pr '(reviewDecision . "CHANGES_REQUESTED"))))
                   'gh-prs-review-changes))))

(ert-deftest gh-prs-age-face/flags-week-old-pull-requests ()
  (cl-flet ((face-at (days)
              (gh-prs--age-face
               (format-time-string "%Y-%m-%dT%H:%M:%SZ"
                                   (time-subtract (current-time)
                                                  (* days 86400))
                                   t))))
    (should (equal (face-at 2) 'shadow))
    (should (equal (face-at 30) 'gh-prs-stale))))

(ert-deftest gh-prs-format-row/marks-drafts ()
  (let ((row
         (substring-no-properties
          (gh-prs--format-row
           (gh-prs-test--pr '(isDraft . t))
           (gh-prs--layout (list (gh-prs-test--pr '(isDraft . t))))))))
    (should (string-search "DRAFT" row))))

;;;; Rendering

(ert-deftest gh-prs-render/inserts-every-section-with-counts ()
  (let ((buf (generate-new-buffer "*gh-prs-test*")))
    (unwind-protect
        (progn
          (with-current-buffer buf (gh-prs-mode))
          (gh-prs--render
           buf
           `(("Needs My Review" ,(gh-prs-test--pr '(number . 7)))
             ("My Pull Requests")))
          (with-current-buffer buf
            (let ((text (substring-no-properties (buffer-string))))
              (should (string-search "Needs My Review (1)" text))
              (should (string-search "My Pull Requests (0)" text))
              (should (string-search "No pull requests." text))
              (should (string-search "#7" text))
              (should (string-search "acme/tools" text)))))
      (kill-buffer buf))))

(ert-deftest gh-prs-at-point/finds-the-pull-request-under-point ()
  (let ((buf (generate-new-buffer "*gh-prs-test-point*")))
    (unwind-protect
        (progn
          (with-current-buffer buf (gh-prs-mode))
          (gh-prs--render buf `(("Section" ,(gh-prs-test--pr '(number . 99)))))
          (with-current-buffer buf
            (goto-char (point-min))
            (should (search-forward "#99" nil t))
            (should (equal (gh-prs-number (gh-prs--at-point)) 99))))
      (kill-buffer buf))))

(provide 'gh-prs-test)

;;; gh-prs-test.el ends here
