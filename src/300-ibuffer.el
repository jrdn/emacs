;;; -*- lexical-binding: t -*-
(use-package ibuffer
  :ensure nil
  :bind (("C-x C-b" . ibuffer)))

(use-package ibuffer-project
  :after (ibuffer)
  :config
  (add-hook
   'ibuffer-hook
   (lambda ()
     (setq ibuffer-filter-groups
           (ibuffer-project-generate-filter-groups))
     (unless (eq ibuffer-sorting-mode 'project-file-relative)
       (ibuffer-do-sort-by-project-file-relative)))))

;; (use-package ibuffer-projectile
;;   :after (ibuffer)
;;   :config
;;   (defun jrdn--ibuffer-projectile-ai-code-root (buffer)
;;     "Return an ibuffer-project root for ai-code BUFFER, if available."
;;     (when (and (fboundp 'ai-code-backends-infra--session-buffer-p)
;;                (fboundp 'ai-code-backends-infra--buffer-session-directory))
;;       (with-current-buffer buffer
;;         (when-let* (((ai-code-backends-infra--session-buffer-p buffer))
;;                     (session-dir (ai-code-backends-infra--buffer-session-directory buffer))
;;                     (default-directory session-dir)
;;                     (root (ignore-errors (projectile-project-root))))
;;           (cons (projectile-project-name) root)))))

;;   (defun jrdn--ibuffer-projectile-tt-root (buffer)
;;     "Return an ibuffer-project root for tt BUFFER, if available."
;;     (with-current-buffer buffer
;;       (when (and (boundp 'tt--buffer-root) tt--buffer-root)
;;         (let ((default-directory tt--buffer-root))
;;           (when-let ((root (ignore-errors (projectile-project-root))))
;;             (cons (projectile-project-name) root))))))

;;   (defun jrdn--ibuffer-projectile-root (orig-fn buffer)
;;     "Teach ibuffer-projectile how to group ai-code and tt BUFFER sessions."
;;     (or (jrdn--ibuffer-projectile-ai-code-root buffer)
;;         (jrdn--ibuffer-projectile-tt-root buffer)
;;         (funcall orig-fn buffer)))

;;   (advice-add 'ibuffer-projectile-root :around #'jrdn--ibuffer-projectile-root)

;;   (defun jrdn--ibuffer-projectile-hook ()
;;     (ibuffer-projectile-set-filter-groups))
;;   (add-hook 'ibuffer-hook #'jrdn--ibuffer-projectile-hook))
