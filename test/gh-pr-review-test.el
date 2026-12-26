;;; gh-pr-review-test.el --- ERT tests for 257-gh-pr-review.el -*- lexical-binding: t -*-

;;; Commentary:

;; Run like gh-prs-test.el (see its header), loading this file instead.

;;; Code:

(require 'ert)
(require 'magit-section)
(let ((src-dir
       (expand-file-name
        "../src"
        (file-name-directory (or load-file-name buffer-file-name)))))
  (add-to-list 'load-path src-dir)
  (load (expand-file-name "256-gh-prs.el" src-dir))
  (load (expand-file-name "257-gh-pr-review.el" src-dir)))

(defconst gh-pr-review-test--diff
  "diff --git a/old.txt b/new.txt
similarity index 90%
rename from old.txt
rename to new.txt
--- a/old.txt
+++ b/new.txt
@@ -1,3 +1,3 @@
 keep
--- dashes
+added
 tail
@@ -10,1 +10,2 @@
 ctx
+more
diff --git a/bin.png b/bin.png
Binary files differ
")

(defun gh-pr-review-test--lines (hunk)
  (mapcar (lambda (l)
            (list (gh-pr-review--line-type l)
                  (gh-pr-review--line-content l)
                  (gh-pr-review--line-old l)
                  (gh-pr-review--line-new l)))
          (gh-pr-review--hunk-lines hunk)))

(ert-deftest gh-pr-review-parse-diff/tracks-lines-per-side ()
  (let* ((files (gh-pr-review--parse-diff gh-pr-review-test--diff))
         (hunks (gh-pr-review--file-hunks (car files))))
    (should (equal (mapcar #'gh-pr-review--file-path files)
                   '("new.txt" "bin.png")))
    (should (= 2 (length hunks)))
    ;; "--- dashes" inside a hunk is a removed line, not a file header.
    (should (equal (gh-pr-review-test--lines (car hunks))
                   '((context "keep" 1 1)
                     (remove "-- dashes" 2 nil)
                     (add "added" nil 2)
                     (context "tail" 3 3))))
    (should (equal (gh-pr-review-test--lines (cadr hunks))
                   '((context "ctx" 10 10) (add "more" nil 11))))
    (should-not (gh-pr-review--file-hunks (cadr files)))))

(defun gh-pr-review-test--render (&optional keep-point)
  (with-temp-buffer
    (gh-pr-review-mode)
    (setq gh-pr-review--repo "acme/tools"
          gh-pr-review--number 42
          gh-pr-review--pr '((title . "Fix") (state . "OPEN") (author (login . "alice"))
                             (headRefName . "h") (baseRefName . "main")
                             (changedFiles . 2) (additions . 2) (deletions . 1))
          gh-pr-review--files (gh-pr-review--parse-diff gh-pr-review-test--diff)
          gh-pr-review--review-comments
          '(((id . 1) (path . "new.txt") (line . 2) (side . "RIGHT")
             (user (login . "bob")) (body . "why?") (created_at . "2026-01-02T00:00:00Z"))
            ((id . 2) (in_reply_to_id . 1) (path . "new.txt") (line . 2) (side . "RIGHT")
             (user (login . "alice")) (body . "because") (created_at . "2026-01-03T00:00:00Z")))
          gh-pr-review--pending
          (list (list :path "new.txt" :line 2 :side "LEFT" :body "staged one")))
    (gh-pr-review--render)
    (if keep-point
        (progn (goto-char (point-min)) (search-forward "tail")
               (let ((pos (point)))
                 (gh-pr-review--render)
                 (cons pos (point))))
      (buffer-string))))

(ert-deftest gh-pr-review-render/attaches-threads-and-pending-to-their-lines ()
  (let ((text (gh-pr-review-test--render)))
    ;; Thread on the added line (RIGHT 2), pending on the removed line (LEFT 2).
    (should (string-match-p "\\+ added\n *@bob.*\n *why\\?\n *@alice.*\n *because\n" text))
    (should (string-match-p "- -- dashes\n *\\[pending\\] staged one\n" text))
    (should (string-match-p "(1 pending)" text))))

(ert-deftest gh-pr-review-render/keeps-point ()
  (let ((r (gh-pr-review-test--render t)))
    (should (= (car r) (cdr r)))))

(ert-deftest gh-pr-review-render/layers-syntax-over-diff-faces ()
  (with-temp-buffer
    (let* ((file (car (gh-pr-review--parse-diff
                       "diff --git a/a.el b/a.el
@@ -1 +1 @@
-(defun old ())
+(defun new ())
")))
           (lines (gh-pr-review--hunk-lines (car (gh-pr-review--file-hunks file))))
           (shown (gh-pr-review--highlight-hunk
                   (gh-pr-review--mode-for "a.el") lines)))
      (dolist (ln lines)
        (gh-pr-review--insert-line "a.el" ln (gethash ln shown))))
    (goto-char (point-min))
    (dolist (want '(gh-pr-review-removed gh-pr-review-added))
      (search-forward "defun")
      (should (equal (get-text-property (match-beginning 0) 'face)
                     (list 'font-lock-keyword-face want))))))

(ert-deftest gh-pr-review-mode/font-lock-keeps-faces ()
  ;; Batch Emacs never turns font-lock on, so call what it would call.
  (with-temp-buffer
    (gh-pr-review-mode)
    (let ((inhibit-read-only t))
      (insert (propertize "x" 'face 'gh-pr-review-added))
      (font-lock-unfontify-region (point-min) (point-max)))
    (should (eq (get-text-property (point-min) 'face) 'gh-pr-review-added))))

(ert-deftest gh-pr-review-highlight/unknown-file-type-is-left-plain ()
  (should-not (gh-pr-review--mode-for "notes.unknown-ext"))
  (should (equal (gh-pr-review--fontify
                  nil (list (make-gh-pr-review--line :content "x")))
                 '("x"))))

(ert-deftest gh-pr-review-line-info/reads-diff-line-properties ()
  (with-temp-buffer
    (insert (propertize "x\n" 'gh-pr-review-path "a.el"
                        'gh-pr-review-line 7 'gh-pr-review-side "RIGHT"))
    (goto-char (point-min))
    (should (equal (gh-pr-review--line-info)
                   '(:path "a.el" :line 7 :side "RIGHT")))
    (erase-buffer)
    (insert "plain")
    (goto-char (point-min))
    (should-not (gh-pr-review--line-info))))

(provide 'gh-pr-review-test)
;;; gh-pr-review-test.el ends here
