;;; -*- lexical-binding: t -*-
(use-package orderless
  :init (setq completion-styles '(orderless partial-completion basic)))

(use-package marginalia
  :if (display-graphic-p)
  :init (marginalia-mode 1)
  :config
  ;; Marginalia can be byte-compiled to call `seconds-to-string' with the
  ;; Emacs 31 calling convention even when the running Emacs only exposes the
  ;; older 1-arg variant. Route relative file ages through Compat explicitly.
  (defun jrdn-marginalia--time-relative (time)
    "Format TIME as a relative age using the Compat shim when needed."
    (setq time (max 0 (float-time (time-since time))))
    (concat
     (if (fboundp 'compat--seconds-to-string)
         (compat--seconds-to-string time 'expanded 'abbrev)
       (seconds-to-string time))
     " ago"))
  (advice-add
   'marginalia--time-relative
   :override #'jrdn-marginalia--time-relative))

;;;
;;; VERTICO
;;;
(use-package vertico
  :after (orderless)
  :init (vertico-mode t)
  :custom
  (enable-recursive-minibuffers t)
  (vertico-cycle t)
  (vertico-count 20)
  :bind (:map vertico-map ("s-<return>" . vertico-exit-input))
  :config
  (if (display-graphic-p)
      (progn
        (require 'vertico-mouse)
        (vertico-mouse-mode 1))
    (require 'vertico-flat)
    (vertico-flat-mode 1)))

;; (use-package vertico-posframe
;;   :if (display-graphic-p)
;;   :after vertico
;;   :custom
;;   (vertico-posframe-border-width 5)
;;   (vertico-posframe-poshandler #'posframe-poshandler-frame-center)
;;   (vertico-posframe-size-function #'jrdn--vertico-posframe-get-size)
;;   :config
;;   (vertico-posframe-mode 0)
;;   (setq-default
;;    vertico-posframe-width 200
;;    vertico-posframe-min-height 20))


;;;
;;; CONSULT
;;;
(use-package consult
  :bind
  (("C-c M-x" . consult-mode-command)
   ("C-c h" . consult-history)
   ("C-c k" . consult-kmacro)
   ("C-c m" . consult-man)
   ("C-c i" . consult-info)

   ("C-s" . consult-line)
   ("C-x b" . consult-buffer)
   ("C-x M-:" . consult-complex-command)
   ("M-:" . consult-complex-command) ;; orig. eval-expression
   ("C-x 4 b" . consult-buffer-other-window) ;; orig. switch-to-buffer-other-window
   ("C-x 5 b" . consult-buffer-other-frame) ;; orig. switch-to-buffer-other-frame

   ("M-y" . consult-yank-pop)

   ("M-s r" . consult-ripgrep)
   ("M-s g" . consult-grep)
   ("M-s f" . consult-find)
   ("M-s l" . consult-line)
   ("M-s L" . consult-line-multi)
   ("M-s e" . emoji-search)

   ("M-s b" . consult-bookmark)
   ("C-x r b" . consult-bookmark) ;; orign. bookmark-jump
   ("C-x r m" . consult-bookmark) ;; orig. bookmark-set

   ("M-g g" . consult-goto-line)
   ("M-g M-g" . consult-goto-line)
   ("M-g m" . consult-mark)
   ("M-g o" . consult-outline)

   :map
   isearch-mode-map
   ("M-e" . consult-isearch-history) ;; orig. isearch-edit-string
   ("M-s e" . consult-isearch-history) ;; orig. isearch-edit-string
   ("M-s l" . consult-line) ;; needed by consult-line to detect isearch
   ("M-s L" . consult-line-multi) ;; needed by consult-line to detect isearch

   :map
   minibuffer-local-map
   ("M-s" . consult-history)
   ("M-r" . consult-history))

  :hook (completion-list-mode . consult-preview-at-point-mode)

  :init
  (setq
   register-preview-delay 0.5
   register-preview-function #'consult-register-format)
  (when (display-graphic-p)
    (advice-add
     #'register-preview
     :override #'consult-register-window))

  :config
  (setq
   consult-narrow-key "<"
   consult-async-input-debounce 0.05
   consult-async-input-throttle 0.1
   consult-async-refresh-delay 0.05)

  (unless (display-graphic-p)
    (setq consult-preview-key nil)))

;; Disabled while trying project.el (see 199-project.el)
;; (use-package consult-projectile
;;   :after (consult projectile)
;;   :bind
;;   (("M-s p" . consult-projectile)
;;    ("M-s P" . consult-projectile-switch-project)))

;;;
;;; EMBARK
;;;
(use-package embark
  :after (consult)
  :bind
  (("C-." . embark-act)
   ("C-M-." . embark-act)
   ("C-;" . embark-dwim)
   ("C-h B" . embark-bindings))
  :init (setq prefix-help-command #'embark-prefix-help-command))
;;   :config
;;   ;; Hide the mode line of the Embark live/completions buffers
;;   (add-to-list 'display-buffer-alist
;;                '("\\`\\*Embark Collect \\(Live\\|Completions\\)\\*"
;;                  nil
;;                  (window-parameters (mode-line-format . none)))))

(use-package embark-consult
  :after (consult)
  :hook (embark-collect-mode . consult-preview-at-point-mode))
