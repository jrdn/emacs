# emacs

My Emacs configuration. Packages are installed with
[elpaca](https://github.com/progfolio/elpaca) on first start.

## Install

    git clone git@github.com:jrdn/emacs.git ~/ws/emacs
    ~/ws/emacs/install.sh

This links `~/.emacs.d/early-init.el` and writes an `~/.emacs.d/init.el` that
loads the checkout. The first start needs network access and takes a while.

Graphical sessions load everything in `src/`. Terminal sessions load `tui.el`.

## Private settings

Neither of these is required.

- `~/.config/emacs-private/NNN-name.el`: loaded in numeric order along with
  `src/`, after any `src/` file with the same number. Prefix a name with `x` to
  skip it. For example, `001-notes.el`:

      (setq jrdn-notes-directory (expand-file-name "~/somewhere/"))

- `~/.emacs.d/private.el`, then `~/.config/private.el`: loaded after
  everything else.

Some features need settings, which can go in `~/.config/private.el`:

    ;; NewsBlur feeds in elfeed; skipped when no user is set.
    (setq jrdn-newsblur-user "me"
          jrdn-newsblur-password "secret")

    ;; Mail: one lieer repo per Gmail account under this directory.
    (setq jrdn-mail-root "~/mail")
    ;; Send-as aliases, as (ADDRESS . ACCOUNT).
    (setq jrdn-mail-extra-from-addresses
          '(("me@example.org" . "me@gmail.com")))
    (setq notmuch-saved-searches
          '((:name "inbox" :query "tag:inbox" :key "i")))

## External tools

Used by some features: git, gh, ripgrep, tmux, mise, a Nerd Font, kubectl (with
stern), kubie, k9s, notmuch and lieer (`gmi`), tt, rex, sqlite3 (for
agent-manager), and the claude, codex, pi and kilo CLIs.

## Tests

See the header of each file in `test/`.
