;;; -*- lexical-binding: t -*-
(defun is-windows ()
  (eq system-type 'windows-nt))

(defun is-linux ()
  (eq system-type 'gnu/linux))

(defun is-mac ()
  (eq system-type 'darwin))

(defun is-linuxish ()
  (or (is-linux) (is-mac)))

(defun jrdn--add-to-exec-path (path &optional append)
  (setenv "PATH"
          (concat (f-expand path) (path-separator) (getenv "PATH")))
  (add-to-list 'exec-path (f-expand path))
  append)

(defconst jrdn-git-worktree-root-default "~/ws/wt")

(defun jrdn--ensure-git-worktree-root ()
  "Set `GIT_WORKTREE_ROOT' when GUI Emacs did not inherit it."
  (unless (getenv "GIT_WORKTREE_ROOT")
    (setenv "GIT_WORKTREE_ROOT"
            (expand-file-name jrdn-git-worktree-root-default))))

;; (when (is-windows)
;;   (global-unset-key (kbd "C-z"))
;;   (jrdn--add-to-exec-path "C:/bin")
;;   (jrdn--add-to-exec-path "D:/bin")
;;   (jrdn--add-to-exec-path "C:/Program Files/Go/bin")
;;   (jrdn--add-to-exec-path "C:/Program Files/PowerShell/7")
;;   (jrdn--add-to-exec-path "C:/ProgramData/chocolatey/bin")
;;   (jrdn--add-to-exec-path "~/bin"))

(when (is-linuxish)
  (use-package mise
    :config (global-mise-mode 1))

  (use-package exec-path-from-shell
    :commands (exec-path-from-shell-initialize)
    :config
    (jrdn--ensure-git-worktree-root)
    (exec-path-from-shell-initialize))

  (jrdn--add-to-exec-path "~/go/bin")
  (jrdn--add-to-exec-path "~/.local/bin")
  (jrdn--add-to-exec-path "~/.krew/bin")
  (jrdn--add-to-exec-path "~/bin")
  (jrdn--add-to-exec-path "/opt/homebrew/bin")
  (jrdn--add-to-exec-path "/opt/homebrew/opt/curl/bin")
  (jrdn--add-to-exec-path "~/.local/share/mise/shims")
  (jrdn--add-to-exec-path "/opt/homebrew/share/google-cloud-sdk/bin"))
