;;; -*- lexical-binding: t -*-

(defun jrdn--magit-repair-any-alias ()
  "Repair Magit's `magit--any' alias when byte-compiled for another Emacs."
  (let ((target
         (and (fboundp 'magit--any) (symbol-function 'magit--any))))
    (when (or (not target)
              (and (symbolp target) (not (fboundp target))))
      (require 'cl-lib)
      (defalias 'magit--any
        (if (fboundp 'member-if)
            #'member-if
          #'cl-member-if)))))

(with-eval-after-load 'magit-base
  (jrdn--magit-repair-any-alias))

(defun jrdn--magit-spacer-wrap (fn)
  "Return a function that calls FN and inserts a newline before its output if non-empty."
  (lambda ()
    (let ((start (point)))
      (funcall fn)
      (when (> (point) start)
        (save-excursion
          (goto-char start)
          (insert "\n"))))))

(use-package magit
  :bind (("C-c g" . magit-status) ("C-c C-g" . magit-status))
  :config
  (autoload 'magit-insert-worktrees "magit-worktree" nil t)
  (autoload 'forge-insert-pullreqs "forge" nil t)
  (autoload 'forge-insert-issues "forge" nil t)
  (autoload 'forge-insert-discussions "forge" nil t)
  (setq
   magit-status-sections-hook
   (list
    #'magit-insert-repo-header
    #'magit-insert-status-headers
    #'magit-insert-remote-header
    ;; #'magit-insert-modules-overview
    ;; #'magit-insert-user-header

    (jrdn--magit-spacer-wrap #'magit-insert-merge-log)
    (jrdn--magit-spacer-wrap #'magit-insert-rebase-sequence)
    (jrdn--magit-spacer-wrap #'magit-insert-am-sequence)
    (jrdn--magit-spacer-wrap #'magit-insert-sequencer-sequence)
    (jrdn--magit-spacer-wrap #'magit-insert-bisect-output)
    (jrdn--magit-spacer-wrap #'magit-insert-bisect-rest)
    (jrdn--magit-spacer-wrap #'magit-insert-bisect-log)
    (jrdn--magit-spacer-wrap #'magit-insert-untracked-files)
    (jrdn--magit-spacer-wrap #'magit-insert-unstaged-changes)
    (jrdn--magit-spacer-wrap #'magit-insert-staged-changes)
    (jrdn--magit-spacer-wrap #'magit-insert-stashes)
    ;; (jrdn--magit-spacer-wrap #'magit-insert-unpushed-to-pushremote)
    ;; (jrdn--magit-spacer-wrap #'magit-insert-unpulled-from-pushremote)
    (jrdn--magit-spacer-wrap #'magit-insert-unpulled-from-upstream)
    (jrdn--magit-spacer-wrap
     #'magit-insert-unpushed-to-upstream-or-recent)
    (jrdn--magit-spacer-wrap #'magit-insert-worktrees)
    (jrdn--magit-spacer-wrap #'magit-insert-local-branches)
    (jrdn--magit-spacer-wrap #'forge-insert-pullreqs)
    ;; TODO add jrdn/ filter for specific repos somehow
    ;;(jrdn--magit-spacer-wrap #'magit-insert-remote-branches)
    (jrdn--magit-spacer-wrap #'forge-insert-issues)
    (jrdn--magit-spacer-wrap #'forge-insert-discussions))
   magit-display-buffer-function #'magit-display-buffer-same-window-except-diff-v1
   magit-bury-buffer-function #'magit-mode-quit-window
   magit-read-worktree-directory-function #'jrdn-magit-read-worktree-directory-offsite
   magit-repository-directories '(("~/ws" . 2))
   magit-log-arguments
   '("--graph"
     "--decorate"
     "--color"
     "--all")))

(use-package magit-lfs
  :after (magit))

(use-package magit-delta
  :after (magit)
  :config (magit-delta-mode 1))

(use-package magit-gh
  :after (magit gh))


(use-package forge
  :after (magit)
  :init (setq forge-add-default-sections nil)
  :config
  ;; active=nil makes state filter strict; active=t ORs state with notification status,
  ;; causing closed/merged PRs with unread notifications to appear.
  (setq forge-status-buffer-default-topic-filters
        (forge--topics-spec
         :type 'topic
         :active nil
         :state 'open
         :order 'newest))
  (setq auth-sources '("~/.authinfo"))
  (if (is-mac)
      ;; setup forge like so:
      ;; security add-internet-password -s USERNAME^forge -s api.github.com -w TOKEN
      (setq auth-sources
            '("~/.authinfo"
              "~/.authinfo.gpg"
              macos-keychain-generic
              macos-keychain-internet))))


(use-package consult-gh
  :after (consult))

(use-package consult-gh-forge
  :after (consult-gh magit forge)
  :config (consult-gh-forge-mode 1))

(use-package diff-hl
  :config (diff-hl-mode 1))

(use-package gh-notify
  :config
  (defun github-notifications ()
    (interactive)
    (forge-pull-notifications)
    (gh-notify)))
