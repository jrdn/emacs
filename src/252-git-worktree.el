;;; -*- lexical-binding: t -*-
;;;
;;; Magit worktree customizations: offsite directory support, marginalia
;;; annotations, and overrides for worktree move/delete/status.
;;;

(defun jrdn-magit-read-worktree-directory-offsite (prompt branch)
  ;; Read GIT_WORKTREE_ROOT lazily so it works regardless of when env is set.
  (when (fboundp 'jrdn--ensure-git-worktree-root)
    (jrdn--ensure-git-worktree-root))
  (let ((magit-read-worktree-offsite-directory
         (file-name-as-directory
          (expand-file-name
           (or (getenv "GIT_WORKTREE_ROOT")
               (and (boundp 'jrdn-git-worktree-root-default)
                    jrdn-git-worktree-root-default)
               "~/ws/wt")))))
    (magit-read-worktree-directory-offsite prompt branch)))

(defvar jrdn-magit--worktree-paths nil)
(defvar jrdn-magit--worktree-annotations nil)

(defun jrdn-magit--worktree-candidate (worktree)
  (abbreviate-file-name (directory-file-name (car worktree))))

(defun jrdn-magit--worktree-annotation (worktree)
  (pcase-let ((`(,_path
                 ,_commit ,branch ,bare ,detached ,_locked ,_prunable)
               worktree))
    (cond
     (branch
      (string-remove-prefix "refs/heads/" branch))
     (detached
      "detached")
     (bare
      "bare"))))

(defun jrdn-marginalia-annotate-magit-worktree (cand)
  (when-let* ((annotation
              (alist-get cand jrdn-magit--worktree-annotations
                         nil nil #'string=)))
    (marginalia--fields
     (annotation :face 'marginalia-documentation))))

(defun jrdn-magit--read-worktree (prompt worktrees &optional default)
  (let* ((jrdn-magit--worktree-paths
          (mapcar
           (lambda (worktree)
             (cons
              (jrdn-magit--worktree-candidate worktree)
              (car worktree)))
           worktrees))
         (jrdn-magit--worktree-annotations
          (mapcar
           (lambda (worktree)
             (cons
              (jrdn-magit--worktree-candidate worktree)
              (jrdn-magit--worktree-annotation worktree)))
           worktrees))
         (completion-extra-properties '(:category magit-worktree))
         (initial-input
          (car (rassoc default jrdn-magit--worktree-paths)))
         (selection
          (magit-completing-read
           prompt
           (mapcar #'car jrdn-magit--worktree-paths)
           nil
           t
           nil
           nil
           initial-input)))
    (alist-get selection jrdn-magit--worktree-paths
               nil
               nil
               #'string=)))

(with-eval-after-load 'marginalia
  (setf (alist-get 'magit-worktree marginalia-annotators)
        '(jrdn-marginalia-annotate-magit-worktree builtin none)))

(with-eval-after-load 'magit-worktree
  (defun jrdn-magit--worktree-path-at-point ()
    (when-let* ((wt (magit-section-value-if 'worktree)))
      (if (listp wt)
          (car wt)
        wt)))

  (defun jrdn-magit-worktree-move (worktree directory)
    "Move existing WORKTREE directory to DIRECTORY."
    (interactive (list
                  (jrdn-magit--read-worktree
                   "Move worktree" (cdr (magit-list-worktrees))
                   (jrdn-magit--worktree-path-at-point))
                  (read-directory-name "Move worktree to: ")))
    (if (file-directory-p (expand-file-name ".git" worktree))
        (user-error "You may not move the main working tree")
      (let ((preexisting-directory (file-directory-p directory)))
        (when (and (zerop
                    (magit-call-git
                     "worktree"
                     "move"
                     worktree
                     (magit--expand-worktree directory)))
                   (not (file-exists-p default-directory))
                   (derived-mode-p 'magit-status-mode))
          (kill-buffer)
          (magit-diff-visit-directory
           (if preexisting-directory
               (concat
                (file-name-as-directory directory)
                (file-name-nondirectory worktree))
             directory)))
        (magit-refresh))))

  (defun jrdn-magit-worktree-delete (worktree)
    "Delete a worktree, defaulting to the worktree at point.
The primary worktree cannot be deleted."
    (interactive (list
                  (jrdn-magit--read-worktree
                   "Delete worktree" (cdr (magit-list-worktrees))
                   (jrdn-magit--worktree-path-at-point))))
    (if (file-directory-p (expand-file-name ".git" worktree))
        (user-error
         "Deleting %s would delete the shared .git directory"
         worktree)
      (let ((primary
             (file-name-as-directory (caar (magit-list-worktrees)))))
        (when (file-exists-p worktree)
          (let (uncommitted)
            (magit-confirm
             (cond
              ((let ((default-directory worktree))
                 (or (magit-anything-modified-p)
                     (magit-untracked-files)))
               (setq uncommitted 'danger))
              (magit-delete-by-moving-to-trash
               'trash)
              ('delete))
             (format "%s worktree \"%s\"%s"
                     (if magit-delete-by-moving-to-trash
                         "Trash"
                       "Delete")
                     (file-name-nondirectory
                      (directory-file-name worktree))
                     (if uncommitted
                         " despite uncommitted changes"
                       ""))
             nil nil (list worktree)))
          (if magit-delete-by-moving-to-trash
              (let ((delete-by-moving-to-trash t))
                (delete-directory worktree t t))
            (magit-call-git "worktree" "remove" "--force" worktree)))
        (if (file-exists-p default-directory)
            (magit-run-git "worktree" "prune")
          (let ((default-directory primary))
            (magit-run-git "worktree" "prune"))
          (when (derived-mode-p 'magit-status-mode)
            (kill-buffer)
            (magit-status-setup-buffer primary))))))

  (defun jrdn-magit-worktree-status (worktree)
    "Show the status for the worktree at point.
If there is no worktree at point, then read one in the
minibuffer.  If the worktree at point is the one whose
status is already being displayed in the current buffer,
then show it in Dired instead."
    (interactive (list
                  (or (jrdn-magit--worktree-path-at-point)
                      (jrdn-magit--read-worktree
                       "Show status for worktree"
                       (seq-remove
                        (lambda (worktree)
                          (equal
                           (car worktree)
                           (directory-file-name (magit-toplevel))))
                        (magit-list-worktrees))))))
    (magit-status-setup-buffer worktree))

  (advice-add
   'magit-worktree-move
   :override #'jrdn-magit-worktree-move)
  (advice-add
   'magit-worktree-delete
   :override #'jrdn-magit-worktree-delete)
  (advice-add
   'magit-worktree-status
   :override #'jrdn-magit-worktree-status))
