;;; -*- lexical-binding: t -*-
(use-package base16-theme)
(use-package batppuccin)
(use-package darktooth-theme)
(use-package doom-themes)
(use-package doric-themes)
(use-package ef-themes)
(use-package evenok)
(use-package standard-themes)
(use-package kaolin-themes)
(use-package kusanagi-theme
  :ensure (:host "github.com" :repo "LionyxML/kusanagi-theme"))
(use-package nerv-theme
  :ensure (:host "github.com" :repo "Senka07/nerv_theme.el"))

(jrdn-elpaca-wait "theme packages")

(defvar jrdn--dark-themes
  '(darktooth-dark
    darktooth-darker
    doric-obsidian
    doric-dark
    base16-penumbra-dark-contrast-plus-plus
    base16-bright
    base16-ashes
    evenok-dark))

(defvar jrdn--light-themes
  '(ef-day
    standard-light
    batppuccin-latte
    standard-light-tinted
    evenok-light))
