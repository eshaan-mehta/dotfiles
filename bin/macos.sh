#!/usr/bin/env bash
# Applies the macOS settings listed in config/macos/defaults.txt.
#
#   macos.sh           Write every setting that differs, then restart the Dock,
#                      Finder and menu bar so they load the new values.
#   macos.sh --check   Print the settings that differ and change nothing.
#                      Exits 0 when there are none.
#
# Settings that already match are left alone, so a second run does nothing.
# Pointer speed is loaded at login; the script says so when it changes it.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SETTINGS_FILE="${MACOS_SETTINGS_FILE:-$REPO_DIR/config/macos/defaults.txt}"

check_only=0
case "${1:-}" in
  "") ;;
  --check) check_only=1 ;;
  *) echo "usage: macos.sh [--check]" >&2; exit 2 ;;
esac

if [ "$(uname)" != "Darwin" ]; then
  echo "macos.sh: not macOS, nothing to do" >&2
  exit 0
fi

# run_defaults <scope> <args...> — `defaults`, with -currentHost for host scope
run_defaults() {
  local scope="$1"; shift
  if [ "$scope" = host ]; then
    defaults -currentHost "$@"
  else
    defaults "$@"
  fi
}

# matches <type> <current> <wanted> — true when the value is already set.
# `defaults read` prints booleans as 1/0 and may print a float as an integer,
# so numbers are compared as numbers rather than as text.
matches() {
  local type="$1" current="$2" wanted="$3"
  case "$type" in
    bool)
      case "$wanted" in true) wanted=1 ;; false) wanted=0 ;; esac
      [ "$current" = "$wanted" ] ;;
    int | float)
      awk -v a="$current" -v b="$wanted" 'BEGIN { exit !(a ~ /^-?[0-9.]+$/ && a + 0 == b + 0) }' ;;
    *)
      [ "$current" = "$wanted" ] ;;
  esac
}

pending=0
restart=""
relogin=0

while read -r scope domain key type value; do
  case "$scope" in "" | \#*) continue ;; esac
  case "$scope" in
    user | host) ;;
    *) echo "macos.sh: bad scope '$scope' for $domain $key in $SETTINGS_FILE" >&2; exit 2 ;;
  esac
  case "$type" in
    bool | int | float | string) ;;
    *) echo "macos.sh: bad type '$type' for $domain $key in $SETTINGS_FILE" >&2; exit 2 ;;
  esac

  if current=$(run_defaults "$scope" read "$domain" "$key" 2>/dev/null); then
    matches "$type" "$current" "$value" && continue
  else
    current="not set"
  fi

  pending=$((pending + 1))
  echo "$domain $key: $current -> $value"
  [ "$check_only" -eq 1 ] && continue

  run_defaults "$scope" write "$domain" "$key" "-$type" "$value"
  case "$domain" in
    com.apple.dock | com.apple.WindowManager) restart="$restart Dock" ;;
    com.apple.finder) restart="$restart Finder" ;;
    com.apple.menuextra.clock | com.apple.controlcenter) restart="$restart ControlCenter" ;;
    com.apple.screencapture) restart="$restart SystemUIServer" ;;
    NSGlobalDomain) relogin=1 ;;
  esac
done < "$SETTINGS_FILE"

if [ "$check_only" -eq 1 ]; then
  [ "$pending" -eq 0 ]
  exit
fi

if [ "$pending" -eq 0 ]; then
  echo "macOS settings: already applied"
  exit 0
fi

# Each process is restarted once, and launchd starts it again by itself.
for proc in Dock Finder ControlCenter SystemUIServer; do
  case " $restart " in
    *" $proc "*) killall "$proc" 2>/dev/null || true ;;
  esac
done

echo "Applied $pending macOS settings."
if [ "$relogin" -eq 1 ]; then
  echo "Log out and back in to load the pointer and scroll settings."
fi
