;; early-init.el -*- lexical-binding: t; -*-

(setq package-enable-at-startup nil)

;; libgccjit derives -mmacosx-version-min from the Darwin version (major - 9),
;; which yields an invalid "18.0" on macOS 27 and makes clang reject it.
(when (eq system-type 'darwin)
  (setq native-comp-driver-options
        (list (format "-mmacosx-version-min=%s"
                      (car (split-string (shell-command-to-string "sw_vers -productVersion")))))))

;; Local Variables:
;; no-byte-compile: t
;; no-native-compile: t
;; no-update-autoloads: t
;; End:
