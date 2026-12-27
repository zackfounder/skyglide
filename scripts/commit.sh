#!/bin/zsh
# The first seven letters of the commit, with a + when a tracked file was changed since.
cd "${0:A:h}/.."
C="$(git rev-parse --short=7 HEAD 2>/dev/null)" || exit 0
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || C+="+"
print -r -- "$C"
