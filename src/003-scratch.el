;;; -*- lexical-binding: t -*-
;;;
;;; SCRATCH
;;;
(setq initial-scratch-message "")

;; Make the scratch buffer respawn with it's content restored when it's killed
;; https://github.com/beacoder/everlasting-scratch
(use-package everlasting-scratch
  :hook ((after-init . everlasting-scratch-mode)))
