;;; -*- lexical-binding: t -*-
(use-package k8s-mode
  :config (setq k8s-search-documentation-browser-function 'browse-url-firefox)
  :hook (k8s-mode . yas-minor-mode))

(use-package kubernetes
  :commands (kubernetes-overview)
  :config
  (setq
   kubernetes-poll-frequency 3600
   kubernetes-redraw-frequency 3600))

(use-package kubed
  :bind (:map jrdn--map ("k" . kubed-transient)))

(use-package kubel
  :bind (:map jrdn--map ("K" . kubel)))

(when (is-linuxish)
  (defun jrdn--kubernetes-contexts ()
    (process-lines "kubectl" "config" "get-contexts" "-o=name"))

  (defun jrdn--kubernetes-namespaces (context)
    (process-lines "kubectl"
                   "--context"
                   context
                   "get"
                   "namespaces"
                   "-o"
                   "custom-columns=:metadata.name"
                   "--no-headers"))

  (defun jrdn--kubernetes-pod-patterns (context namespace)
    (ignore-errors
      (process-lines "kubectl"
                     "--context"
                     context
                     "--namespace"
                     namespace
                     "get"
                     "pods"
                     "-o"
                     "custom-columns=:metadata.name"
                     "--no-headers")))

  (defun jrdn--select-kubernetes-context (&optional prompt)
    (let ((contexts (jrdn--kubernetes-contexts)))
      (unless contexts
        (user-error "No Kubernetes contexts found"))
      (completing-read (or prompt "Context: ") contexts nil t)))

  (defun jrdn--select-kubernetes-namespace (context &optional prompt)
    (let ((namespaces (jrdn--kubernetes-namespaces context)))
      (unless namespaces
        (user-error "No Kubernetes namespaces found for context %s"
                    context))
      (completing-read
       (or prompt (format "Namespace (%s): " context)) namespaces
       nil t)))

  (defun jrdn--select-stern-pattern (context namespace)
    (let ((patterns
           (jrdn--kubernetes-pod-patterns context namespace)))
      (completing-read
       (format "Pattern (%s/%s): " context namespace) patterns
       nil nil nil nil (car patterns))))

  (defun kubie (context namespace)
    (interactive (list
                  (jrdn--select-kubernetes-context "Kubie context: ")
                  (jrdn--select-kubernetes-namespace
                   "Kubie namespace: ")))
    (terminal-command
     (format "kubie exec %s %s zsh -li"
             (shell-quote-argument context)
             (shell-quote-argument namespace))
     (format "kubie %s/%s" context namespace)))


  (defun k9s (context namespace)
    (interactive (let ((context
                        (jrdn--select-kubernetes-context
                         "k9s context: ")))
                   (list
                    context
                    (jrdn--select-kubernetes-namespace
                     context "k9s namespace: "))))
    (terminal-command
     (format "kubie exec %s %s k9s"
             (shell-quote-argument context)
             (shell-quote-argument namespace))
     (format "k9s %s/%s" context namespace)))

  (defun stern (context namespace pattern)
    (interactive (let* ((context
                         (jrdn--select-kubernetes-context
                          "Stern context: "))
                        (namespace
                         (jrdn--select-kubernetes-namespace
                          context "Stern namespace: ")))
                   (list
                    context namespace
                    (jrdn--select-stern-pattern context namespace))))
    (terminal-command
     (format "kubie exec %s %s kubectl stern %s"
             (shell-quote-argument context)
             (shell-quote-argument namespace)
             (shell-quote-argument pattern))
     (format "stern %s/%s %s" context namespace pattern))))
