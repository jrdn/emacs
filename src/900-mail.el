;;; -*- lexical-binding: t -*-
(require 'message)

;;;
;;; Sending through lieer
;;;
;; Each lieer repo under `jrdn-mail-root' has a .gmailieer.json naming its
;; Gmail account. Mail is sent with `gmi send' from the repo whose account
;; matches the From: address, so every account sends with lieer's own OAuth
;; token and no SMTP credentials are needed. Gmail files the sent copy itself
;; and `gmi send' pulls it into the maildir, so there is no FCC.

(defvar jrdn-mail-root "~/mail"
  "Directory holding one lieer repo per Gmail account.")

(defvar jrdn-mail-extra-from-addresses nil
  "Alist of (ADDRESS . ACCOUNT) for Gmail send-as aliases.
ACCOUNT is the account address of the lieer repo that sends for
ADDRESS. Set it in private.el, for example
  (setq jrdn-mail-extra-from-addresses
        \\='((\"me@example.org\" . \"me@gmail.com\")))")

(defun jrdn-mail--lieer-account (dir)
  "Return the Gmail account of the lieer repo DIR, or nil."
  (let ((config (expand-file-name ".gmailieer.json" dir)))
    (when (file-readable-p config)
      (with-temp-buffer
        (insert-file-contents config)
        (let ((account
               (alist-get
                'account (json-parse-buffer :object-type 'alist))))
          ;; "me" is lieer's placeholder when init was given no address.
          (when (and (stringp account) (not (equal account "me")))
            (downcase account)))))))

(defun jrdn-mail-lieer-accounts ()
  "Return an alist of (ACCOUNT . DIR) for each lieer repo in `jrdn-mail-root'."
  (let (accounts)
    (dolist (dir
             (directory-files (expand-file-name jrdn-mail-root)
                              t directory-files-no-dot-files-regexp))
      (when-let* (((file-directory-p dir))
                  (account (jrdn-mail--lieer-account dir)))
        (push (cons account dir) accounts)))
    (nreverse accounts)))

(defun jrdn-mail-lieer-dir-for (address)
  "Return the lieer repo that sends mail from ADDRESS, or nil."
  (let* ((address (downcase address))
         (account
          (or (cdr (assoc address jrdn-mail-extra-from-addresses))
              address)))
    (cdr (assoc (downcase account) (jrdn-mail-lieer-accounts)))))

(defun jrdn-mail-send-with-lieer ()
  "Send the current message with `gmi send' from the repo for its From address.
Used as `message-send-mail-function'. Refuses to send when no repo
matches, so mail never goes out through the wrong account."
  (let* ((from
          (save-restriction
            (message-narrow-to-headers-or-head)
            (message-fetch-field "from")))
         (address
          (cadr (mail-extract-address-components (or from ""))))
         (dir (and address (jrdn-mail-lieer-dir-for address)))
         (gmi (executable-find "gmi")))
    (unless address
      (user-error "Message has no From: address"))
    (unless dir
      (user-error "No lieer repo sends as %s; known accounts: %s"
                  address
                  (mapconcat #'car (jrdn-mail-lieer-accounts) ", ")))
    (unless gmi
      (user-error "gmi is not on exec-path"))
    (let ((sendmail-program gmi)
          (message-sendmail-extra-arguments
           (list "send" "--quiet" "-t" "-C" dir))
          ;; gmi ignores -f; Gmail uses the From: header.
          (message-sendmail-f-is-evil t))
      (message-send-mail-with-sendmail))))


;;;
;;; NOTMUCH
;;;
(defconst jrdn-mail-trash-tags '("+trash" "-inbox" "-unread")
  "Tag changes that trash a message; lieer syncs `trash' to Gmail's Trash.")

(defun jrdn-mail-search-trash-thread (&optional untrash beg end)
  "Trash the selected thread or region, like `notmuch-search-archive-thread'.
With a prefix argument, undo it. Advances to the next thread when finished."
  (interactive (cons current-prefix-arg (notmuch-interactive-region)))
  (notmuch-search-tag
   (notmuch-tag-change-list jrdn-mail-trash-tags untrash) beg end)
  (when (eq beg end)
    (notmuch-search-next-thread)))

(use-package notmuch
  :bind (:map notmuch-search-mode-map ("d" . jrdn-mail-search-trash-thread))
  :custom
  (notmuch-archive-tags '("-inbox" "-unread"))
  ;; The stock keys, except "d" tags `trash', the tag lieer syncs to Gmail's
  ;; Trash; the stock `deleted' tag is only a local label.
  (notmuch-tagging-keys
   '(("a" notmuch-archive-tags "Archive")
     ("u" notmuch-show-mark-read-tags "Mark read")
     ("f" ("+flagged") "Flag")
     ("s" ("+spam" "-inbox") "Mark as spam")
     ("d" jrdn-mail-trash-tags "Trash")
     ("t" ("+todo") "Todo")))
  (notmuch-search-oldest-first nil)
  ;; Gmail keeps the sent copy; an FCC would file a second one.
  (notmuch-fcc-dirs nil)
  (mail-user-agent 'notmuch-user-agent)
  (message-send-mail-function #'jrdn-mail-send-with-lieer)
  (send-mail-function #'jrdn-mail-send-with-lieer)
  (message-kill-buffer-on-exit t)

  ;; Reading HTML mail: render it with shr minus the sender's colors/fonts, and
  ;; let RET on a part button open it (e.g. an HTML part in the browser) instead
  ;; of saving it. (notmuch already prefers a plain-text part over HTML.)
  (shr-use-colors nil)
  (shr-use-fonts nil)
  (shr-width 80)
  (notmuch-show-part-button-default-action #'notmuch-show-view-part))

;; `notmuch-saved-searches' is set in ~/.config/private.el.

;; No system mailcap on macOS, so notmuch's "view part" (. v, or RET on a part
;; button) has no viewer for HTML; hand it to the default browser via `open'.
(with-eval-after-load 'mailcap
  (setopt mailcap-user-mime-data '(("open %s" "text/html"))))


;;;
;;; Non-blocking poll
;;;
;; Fetching mail (gmi sync) is slow, so the stock synchronous `notmuch-poll'
;; would freeze Emacs. Run it as a process instead and refresh notmuch buffers
;; when it finishes. Where ~/.local/bin/mail-sync exists it does the lieer sync
;; plus `notmuch new'; elsewhere plain `notmuch new'. mail-sync exits 75 when a
;; sync is already running.

(defun jrdn-notmuch-poll-async (&optional _)
  "Sync and index mail in the background, then refresh notmuch buffers."
  (interactive)
  (if (process-live-p (get-buffer-process "*notmuch-poll*"))
      (message "Already polling mail...")
    (message "Polling mail...")
    (with-current-buffer (get-buffer-create "*notmuch-poll*")
      (erase-buffer))
    (make-process
     :name "notmuch-poll"
     :buffer "*notmuch-poll*"
     :command
     (let ((sync (expand-file-name "~/.local/bin/mail-sync")))
       (if (file-executable-p sync)
           (list sync)
         (list notmuch-command "new")))
     :noquery t
     :sentinel
     (lambda (proc _event)
       (when (memq (process-status proc) '(exit signal))
         (pcase (process-exit-status proc)
           (0
            (message "Polling mail...done")
            (notmuch-refresh-all-buffers))
           (75
            (message "Mail sync already running in the background")
            (notmuch-refresh-all-buffers))
           (_ (message "Mail sync failed; see *notmuch-poll*"))))))))

(defun jrdn-notmuch-poll-and-refresh-async ()
  "Poll in the background; the sentinel refreshes every notmuch buffer."
  (interactive)
  (jrdn-notmuch-poll-async))

(with-eval-after-load 'notmuch-lib
  (advice-add 'notmuch-poll :override #'jrdn-notmuch-poll-async)
  (advice-add
   'notmuch-poll-and-refresh-this-buffer
   :override #'jrdn-notmuch-poll-and-refresh-async))

;;;
;;; Composing: unwrapped text plus an HTML part
;;;
;; Don't hard-wrap outgoing mail. `message-mode' turns on auto-fill whenever
;; `message-fill-column' is set, so clear it and wrap on screen instead. Each
;; paragraph goes out as one long line, which every client reflows.
(setopt message-fill-column nil)
(add-hook 'message-mode-hook #'visual-line-mode)

(defun jrdn-mail-htmlize-on-send ()
  "Add an HTML alternative with `org-mime-htmlize' unless there is one already.
Runs from `message-send-hook', so a manual \\[org-mime-htmlize] isn't
done twice. The body is read as Org markup."
  (unless (save-excursion
            (save-restriction
              (widen)
              (goto-char (point-min))
              (search-forward "<#multipart type=alternative>" nil t)))
    (require 'org-mime)
    ;; With an active region org-mime converts only the region.
    (let ((mark-active nil))
      (org-mime-htmlize))))

;; Added here, not in org-mime's :config: `:bind' defers loading org-mime
;; until the first C-c M-o, so a hook in :config never runs before that.
(add-hook 'message-send-hook #'jrdn-mail-htmlize-on-send)

(use-package org-mime
  :after (notmuch message)
  :bind (:map message-mode-map ("C-c M-o" . org-mime-htmlize))
  :config
  (setq org-mime-export-options
        '(:with-latex
          imagemagick
          :section-numbers nil
          ;; Each newline typed becomes a <br> (e.g. "Thanks," / name).
          :preserve-breaks t
          ;; Keep snake_case from turning into a subscript.
          :with-sub-superscript nil
          :with-author nil
          :with-toc nil)))
