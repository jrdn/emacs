#!/usr/bin/env bash
# Point ~/.emacs.d at this checkout. Safe to run again.
set -euo pipefail

dir=$(cd "$(dirname "$0")" && pwd)
marker=';; THIS FILE MANAGED IN CONFIG REPO, DO NOT EDIT'
mkdir -p ~/.emacs.d

# Keep a copy of any init files this script didn't write.
if [ -e ~/.emacs.d/init.el ] && ! grep -qF "$marker" ~/.emacs.d/init.el; then
  mv -i ~/.emacs.d/init.el ~/.emacs.d/init.el.bak
fi
if [ -e ~/.emacs.d/early-init.el ] && [ ! -L ~/.emacs.d/early-init.el ]; then
  mv -i ~/.emacs.d/early-init.el ~/.emacs.d/early-init.el.bak
fi

ln -fs "$dir/early-init.el" ~/.emacs.d/early-init.el
printf '%s\n' ';;; -*- lexical-binding: t -*-' "$marker" \
  "(load-file \"$dir/emacs.el\")" > ~/.emacs.d/init.el
