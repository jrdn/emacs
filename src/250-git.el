;;; -*- lexical-binding: t -*-

(defun pr-url ()
  "Copy the URL for the selected PR to the clipboard"
  (interactive)
  (let ((url
         (forge-get-url
          (forge-get-topic (forge-read-pullreq "Get Pullreq")))))
    (kill-new url)
    (message url)))


(defun gh-dash ()
  (interactive)
  (terminal-command "gh dash"))
