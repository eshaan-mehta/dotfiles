#!/bin/bash
# Commits and pushes changes in ~/dotfiles, and pulls changes made on other machines.
# Invoked by launchd (see ../launchd/com.user.dotfiles-sync.plist) when a file
# in the repo changes, and once an hour.
#
# A run with nothing to do must not write anything inside the repo. launchd
# watches the whole folder, .git included, so a run that writes there starts
# another run a minute later. `git pull` rewrites .git/FETCH_HEAD even when it
# fetches nothing or fails, which used to make this script run once a minute
# forever. So it only talks to the remote when it has just found changes to
# commit, or when the last attempt is older than SYNC_INTERVAL.
#
# It prints a line only when it commits, pulls, pushes or fails, so the log
# (~/Library/Logs/dotfiles-sync.log) has one entry per event.

set -euo pipefail

REPO_DIR="${DOTFILES_DIR:-$HOME/dotfiles}"
STATE_DIR="${DOTFILES_SYNC_STATE_DIR:-$HOME/Library/Caches/dotfiles-sync}"
SYNC_INTERVAL="${DOTFILES_SYNC_INTERVAL:-3600}"   # seconds between attempts when nothing changed
STAMP="$STATE_DIR/last-attempt"

cd "$REPO_DIR"

# Without this, `git status` may refresh .git/index, which counts as a write.
export GIT_OPTIONAL_LOCKS=0

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }

dirty=0
if [ -n "$(git status --porcelain)" ]; then
    dirty=1
fi

stale=1
if [ -f "$STAMP" ]; then
    age=$(( $(date +%s) - $(stat -f %m "$STAMP") ))
    if [ "$age" -lt "$SYNC_INTERVAL" ]; then
        stale=0
    fi
fi

# Nothing to commit and the remote was tried recently: leave the repo untouched.
# A commit whose push failed is retried when the stamp goes stale.
if [ "$dirty" -eq 0 ] && [ "$stale" -eq 0 ]; then
    exit 0
fi

mkdir -p "$STATE_DIR"
touch "$STAMP"

# Pull first so commits don't fail with non-fast-forward when another machine pushed.
# --autostash protects any uncommitted local edits during the rebase.
before=$(git rev-parse HEAD)
if out=$(git pull --rebase --autostash origin main 2>&1); then
    after=$(git rev-parse HEAD)
    if [ "$before" != "$after" ]; then
        log "pulled ${before:0:7}..${after:0:7}"
    fi
else
    log "pull failed:"
    echo "$out" | sed 's/^/    /'
fi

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
# above, so a commit whose push failed earlier (expired credential, no network)
# goes out on a later run.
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
    log "push failed:"
    echo "$out" | sed 's/^/    /'
    exit 1
fi
