#!/bin/bash
# Commits and pushes changes in ~/dotfiles.
# Invoked by launchd (see ../launchd/com.user.dotfiles-sync.plist) when a file
# in the repo changes.
#
# It never pulls. Changes made on another machine are fetched by hand:
#   git -C ~/dotfiles pull --rebase
# If the remote has commits this machine doesn't, the push is rejected and the
# commit stays local until that pull is done; the next run then pushes it.
#
# A run with nothing to do must not write anything inside the repo. launchd
# watches the whole folder, .git included, so a run that writes there can start
# another run. This script used to `git pull` on every run, which rewrites
# .git/FETCH_HEAD even when nothing is fetched, and so ran once a minute forever.
#
# It prints a line only when it commits, pushes or fails, so the log
# (~/Library/Logs/dotfiles-sync.log) has one entry per event.

set -euo pipefail

REPO_DIR="${DOTFILES_DIR:-$HOME/dotfiles}"
cd "$REPO_DIR"

# Without this, `git status` may refresh .git/index, which counts as a write.
export GIT_OPTIONAL_LOCKS=0

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }

if [ -n "$(git status --porcelain)" ]; then
    git add -A

    DIFF=$(git diff --staged)
    MSG=$(echo "$DIFF" | ollama run dotfiles-commit --nowordwrap 2>/dev/null | tr '\n' ' ' | xargs || true)

    if [ -z "$MSG" ]; then
        MSG="auto-sync: $(date '+%Y-%m-%d %H:%M:%S %Z') on $(hostname -s)"
    fi

    # -c commit.gpgsign=false bypasses Yubikey GPG signing — auto-commits run
    # in the background and can't touch the Yubikey.
    git -c commit.gpgsign=false commit -q -m "$MSG"
    log "committed $(git rev-parse --short HEAD): $MSG"
fi

# Push whenever the branch is ahead of its upstream, not just when we committed
# above, so a commit whose push failed earlier (no network, or a rejected push
# that a manual pull has since fixed) goes out on a later run. A failed push
# writes nothing in the repo, so it doesn't start another run by itself.
if ! git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    # No upstream yet (fresh clone) — set it while pushing.
    push_cmd=(git push -q -u origin main)
elif [ -n "$(git rev-list '@{u}..HEAD')" ]; then
    push_cmd=(git push -q)
else
    exit 0
fi

if out=$("${push_cmd[@]}" 2>&1); then
    log "pushed $(git rev-parse --short HEAD)"
else
    case "$out" in
        *rejected*) log "push rejected: the remote has commits this machine doesn't. Run: git -C ~/dotfiles pull --rebase" ;;
        *) log "push failed:" ;;
    esac
    echo "$out" | sed 's/^/    /'
    exit 1
fi
