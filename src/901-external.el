;;; -*- lexical-binding: t -*-
(defun goland-here ()
  (interactive)
  (start-process "goland" nil "goland" "."))

(defun intellij-here ()
  (interactive)
  (start-process "idea" nil "idea" "."))

(defun project-vscode ()
  "Open current project in VSCode"
  (interactive)
  (vscode-dir (project-root (project-current t))))

(defun vscode-here ()
  "Open current directory in VSCode"
  (interactive)
  (vscode-dir default-directory))

(defun vscode-dir (dir)
  "Open directory with VSCode"
  (let* ((targetDir (expand-file-name dir))
         (args `(,(concat "vscode " targetDir) nil "code")))
    (if buffer-file-name
        (progn
          (setq args (append args
                             (list "--goto"
                                   (concat
                                    buffer-file-name
                                    ":"
                                    (prin1-to-string (line-number-at-pos))))))))
    (setq args (append args (list targetDir)))
    (message (prin1-to-string args))
    (apply #'start-process args)))
