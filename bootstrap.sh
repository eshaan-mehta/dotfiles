#!/usr/bin/env bash
set -euo pipefail

# One-shot setup for this dotfiles repo.
# - Symlinks selected files into $HOME
# - Links LazyVim: ~/.config/nvim -> ~/dotfiles/config/nvim
# - Sets up a repo-scoped SSH deploy key so auto-sync can push unattended
# - Installs oh-my-zsh unprompted (.zshrc needs it, and it isn't a brew formula)
# - Optionally installs the apps offered below, Claude Code, the auto-sync
#   agent, and its Ollama model
# - Links the Rex and tmux configs, and offers the saved settings for Loop,
#   Homerow, Scroll Reverser and Rex (bin/app-prefs.py) and the macOS settings
#   (bin/macos.sh)
#
# Safe to rerun — symlinks are idempotent, optional installs only prompt when not yet installed.
#
# COMMON USAGE:
#   ./bootstrap.sh                 Standard setup, prompts for optional installs
#
# Anything that varies between machines is asked as a question here rather than
# left as a manual step, and the answers are written to untracked files:
#   ~/.gitconfig.local             This machine's git identity, prompted for below. Everything
#                                  outside ~/dotfiles uses it; ~/dotfiles always commits as the
#                                  personal identity in config/git/personal.
#   ~/.gitconfig.scoped            Written only if that identity is restricted to one directory.
#   ~/.zshrc.local                 Shell config specific to this machine. Still manual.
#
# Prompts are skipped when there's no terminal, so a piped run completes with
# defaults instead of dying on a question.

REPO_DIR="$HOME/dotfiles"

# Takes no arguments; anything passed is ignored.

# --- Prompt helpers ---
#
# Every question goes through these, so a run without a terminal (piped
# installer, CI) can't hang or die partway. A bare `read` returns
# non-zero at EOF and `set -e` turns that into an abort — which used to kill
# this script at the first prompt on any non-interactive run, before it had
# linked anything.

can_prompt() { [ -t 0 ]; }

# confirm <prompt> [default:y|n] — true for yes
confirm() {
  local prompt="$1" default="${2:-n}" reply="" hint="[y/N]"
  [ "$default" = "y" ] && hint="[Y/n]"
  if ! can_prompt; then [ "$default" = "y" ]; return; fi
  read -r -p "$prompt $hint " reply || reply=""
  [[ "${reply:-$default}" =~ ^[Yy]$ ]]
}

# ask <varname> <prompt> [default] — answer lands in <varname>
ask() {
  local __var="$1" __prompt="$2" __default="${3:-}" __reply=""
  if can_prompt; then
    if [ -n "$__default" ]; then
      read -r -p "$__prompt [$__default]: " __reply || __reply=""
    else
      read -r -p "$__prompt: " __reply || __reply=""
    fi
  fi
  printf -v "$__var" '%s' "${__reply:-$__default}"
}

if [ ! -d "$REPO_DIR/.git" ]; then
  echo "Error: expected repo at $REPO_DIR" >&2
  echo "Clone first: git clone https://github.com/eshaan-mehta/dotfiles.git $REPO_DIR" >&2
  exit 1
fi

cd "$REPO_DIR"

if command -v brew &>/dev/null; then
    if brew bundle check --file="$REPO_DIR/Brewfile" &>/dev/null; then
        echo "Brewfile: all dependencies already installed"
    else
        echo "Brewfile: missing —"
        brew bundle check --file="$REPO_DIR/Brewfile" --verbose 2>/dev/null \
            | grep -Ev '^(==>|✔)' | sed 's/^/  /' || true
        if confirm "Install them?" y; then
            brew bundle --file="$REPO_DIR/Brewfile"
        fi
    fi
else
    echo "Warning: homebrew not found, skipping Brewfile install" >&2
fi

# --- Optional installs (prompt only when not already present) ---

# optional_cask <Name.app> <cask> <description> — offer a GUI app via Homebrew.
#
# Presence is judged by the .app bundle rather than `brew list --cask`: a .dmg
# install is invisible to brew, and neither app puts a binary on PATH. Nothing
# is offered when the app is already present — `brew upgrade` covers updates.
optional_cask() {
  local app="$1" cask="$2" desc="$3"
  if [ -d "/Applications/$app" ] || [ -d "$HOME/Applications/$app" ]; then
    echo "$cask: already installed"
    return 0
  fi
  if ! command -v brew &>/dev/null; then
    echo "Warning: homebrew not found, skipping $cask" >&2
    return 0
  fi
  if confirm "$desc is not installed. Install it?" y; then
    # `brew install` is a silent no-op when brew already lists the cask, which
    # is the state after the bundle was dragged to the Trash — reinstall restores it.
    if brew list --cask "$cask" &>/dev/null; then
      brew reinstall --cask "$cask"
    else
      brew install --cask "$cask"
    fi
  fi
}

optional_cask Ghostty.app ghostty "Ghostty (terminal emulator; this repo tracks its config)"
optional_cask cmux.app    cmux    "cmux (Ghostty-based terminal with vertical tabs and agent notifications)"
optional_cask "Visual Studio Code.app" visual-studio-code "Visual Studio Code"
optional_cask "Scroll Reverser.app"    scroll-reverser    "Scroll Reverser (separate scroll directions for mouse and trackpad)"
optional_cask Rex.app          rex-app       "Rex (terminal multiplexer with persistent sessions; this repo tracks its config)"
optional_cask Tailscale.app    tailscale-app "Tailscale (mesh VPN)"
optional_cask Loop.app         loop          "Loop (window manager; this repo tracks its settings)"
optional_cask Homerow.app      homerow       "Homerow (keyboard shortcuts for every button on screen; this repo tracks its settings)"
optional_cask superwhisper.app superwhisper  "superwhisper (dictation)"
optional_cask Obsidian.app     obsidian      "Obsidian (Markdown notes)"
optional_cask Vorssaint.app    vorssaint     "Vorssaint (menu bar keep-awake, system monitor and volume mixer)"

if command -v claude &>/dev/null; then
    _v=$(claude --version 2>/dev/null | head -1 || true)
    if confirm "Claude Code is already installed${_v:+ ($_v)}. Reinstall over it?"; then
        curl -fsSL https://claude.ai/install.sh | bash
    fi
elif confirm "Claude Code is not installed. Install it?" y; then
    curl -fsSL https://claude.ai/install.sh | bash
fi

if command -v ollama &>/dev/null; then
    if ollama list 2>/dev/null | grep -q "dotfiles-commit"; then
        if confirm "Ollama model 'dotfiles-commit' already exists. Rebuild it from config/ollama/Modelfile?"; then
            ollama create dotfiles-commit -f "$REPO_DIR/config/ollama/Modelfile"
        fi
    elif confirm "Ollama model 'dotfiles-commit' is missing; auto-sync uses it to write commit messages. Create it?" y; then
        ollama create dotfiles-commit -f "$REPO_DIR/config/ollama/Modelfile"
    fi
fi

sync_plist="$HOME/Library/LaunchAgents/com.user.dotfiles-sync.plist"
if [ -f "$sync_plist" ]; then
    if confirm "Auto-sync agent is already installed. Reinstall and reload it?"; then
        bash "$REPO_DIR/install.sh"
    fi
elif confirm "Auto-sync agent is not installed; it watches ~/dotfiles and commits and pushes changes. Install it?" y; then
    bash "$REPO_DIR/install.sh"
fi

# --- Symlinks ---

# Named up front so messages can reference it, but only created when something
# is actually displaced — otherwise every re-run leaves an empty directory in $HOME.
backup_dir="$HOME/.dotfiles-backup-$(date +%F-%H%M%S)"

backup_if_needed() {
  local target="$1"
  if [ -e "$target" ] && [ ! -L "$target" ]; then
    mkdir -p "$backup_dir"
    mv "$target" "$backup_dir/"
  fi
}

link_file() {
  local src="$1"
  local dest="$2"
  # Say what's changing. Already-correct links are silent so a re-run only
  # reports real differences; a replaced regular file is kept in $backup_dir,
  # and repointing a symlink discards nothing.
  if [ -L "$dest" ]; then
    local current
    current=$(readlink "$dest")
    [ "$current" = "$src" ] && return 0
    echo "  relink $dest: $current -> $src"
  elif [ -e "$dest" ]; then
    echo "  replace $dest (regular file, moved to $backup_dir/)"
  fi
  backup_if_needed "$dest"
  ln -sfn "$src" "$dest"
}

for f in .zshrc .zshenv .bash_profile .bashrc; do
  if [ -e "$REPO_DIR/$f" ]; then
    link_file "$REPO_DIR/$f" "$HOME/$f"
  fi
done

# --- oh-my-zsh ---
#
# Installed unprompted because .zshrc depends on it, and it isn't a brew formula
# so it can't ride along in the Brewfile.
#
# Runs *after* the symlink above on purpose. --keep-zshrc only skips writing a
# template when a ~/.zshrc already exists (the installer checks for a symlink
# too), so linking first means it leaves this repo's file alone instead of
# dropping a template that bootstrap would immediately back up and replace.
# --unattended skips the shell change and stops it launching an interactive zsh.
if [ -d "$HOME/.oh-my-zsh" ]; then
    echo "oh-my-zsh: already installed"
else
    echo "oh-my-zsh: installing"
    sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" \
        "" --unattended --keep-zshrc
fi

if [ -e "$REPO_DIR/.gitconfig" ]; then
  link_file "$REPO_DIR/.gitconfig" "$HOME/.gitconfig"
fi

# Pin the personal identity on this clone directly. Repo-local config beats
# anything global, so dotfiles commits stay personal even if ~/.gitconfig.local
# sets an identity machine-wide, and even if this clone lives somewhere the
# tracked includeIf pattern doesn't match. Values come from the tracked file
# so there's still one source of truth.
personal_cfg="$REPO_DIR/config/git/personal"
if [ -e "$personal_cfg" ]; then
  git -C "$REPO_DIR" config user.name  "$(git config -f "$personal_cfg" --get user.name)"
  git -C "$REPO_DIR" config user.email "$(git config -f "$personal_cfg" --get user.email)"
fi

# This machine's identity, for everything outside ~/dotfiles. The tracked
# .gitconfig sets useConfigOnly, so without this git refuses to commit rather
# than quietly inventing an address from username@hostname.
write_local_identity=1
if [ -e "$HOME/.gitconfig.local" ]; then
  write_local_identity=0
  _cur=$(git config -f "$HOME/.gitconfig.local" --get user.email 2>/dev/null || true)
  if confirm "~/.gitconfig.local already exists (${_cur:-no identity set}). Overwrite it?"; then
    write_local_identity=1
  fi
fi

if [ "$write_local_identity" -eq 1 ]; then
  git_name=""; git_email=""; scope_dir=""
  if can_prompt; then
    echo ""
    echo "Git identity for this machine. Used everywhere except ~/dotfiles,"
    echo "which always commits as the personal identity tracked in this repo."
    echo "Leave the email blank to skip and write a stub instead."
    ask git_name  "  Name"  "$(git config --get user.name || true)"
    ask git_email "  Email"
    if [ -n "$git_email" ]; then
      ask scope_dir "  Restrict it to one directory (blank = whole machine), e.g. ~/dev"
    fi
  fi

  if [ -z "$git_email" ]; then
    cat > "$HOME/.gitconfig.local" <<'LOCALCFG'
# This machine's git identity. Included by ~/.gitconfig, and nothing here is
# tracked in dotfiles. Until a [user] block exists here, git refuses to commit
# outside ~/dotfiles rather than guessing an address (user.useConfigOnly).
#
#   [user]
#       name = Your Name
#       email = you@example.com
#
# To apply it only under one directory instead of machine-wide:
#   [includeIf "gitdir:~/some/dir/"]
#       path = ~/.gitconfig.scoped
LOCALCFG
    echo "Wrote ~/.gitconfig.local stub — add a [user] block before committing outside ~/dotfiles"
  elif [ -n "$scope_dir" ]; then
    case "$scope_dir" in */) ;; *) scope_dir="$scope_dir/" ;; esac
    cat > "$HOME/.gitconfig.scoped" <<SCOPEDCFG
[user]
	name = $git_name
	email = $git_email
SCOPEDCFG
    cat > "$HOME/.gitconfig.local" <<LOCALCFG
# This machine's git identity, scoped to one directory. Not tracked.
[includeIf "gitdir:$scope_dir"]
	path = ~/.gitconfig.scoped
LOCALCFG
    echo "Wrote ~/.gitconfig.local — $git_email applies under $scope_dir"
  else
    cat > "$HOME/.gitconfig.local" <<LOCALCFG
# This machine's git identity. Not tracked.
[user]
	name = $git_name
	email = $git_email
LOCALCFG
    echo "Wrote ~/.gitconfig.local — $git_email applies outside ~/dotfiles"
  fi
fi

mkdir -p "$HOME/.config"
if [ -e "$REPO_DIR/config/nvim" ]; then
  backup_if_needed "$HOME/.config/nvim"
  ln -sfn "$REPO_DIR/config/nvim" "$HOME/.config/nvim"
else
  echo "Note: $REPO_DIR/config/nvim not found; skipping nvim link" >&2
fi

mkdir -p "$HOME/.config/git"
if [ -e "$REPO_DIR/config/git/ignore" ]; then
  link_file "$REPO_DIR/config/git/ignore" "$HOME/.config/git/ignore"
fi

# Ghostty reads both its macOS Application Support directory and
# $XDG_CONFIG_HOME/ghostty/config. cmux renders with Ghostty's engine but reads
# only the XDG path, so the same file is linked at both.
ghostty_cfg="$REPO_DIR/config/ghostty/config.ghostty"
ghostty_dir="$HOME/Library/Application Support/com.mitchellh.ghostty"
if [ -e "$ghostty_cfg" ]; then
  mkdir -p "$ghostty_dir" "$HOME/.config/ghostty"
  link_file "$ghostty_cfg" "$ghostty_dir/config.ghostty"
  link_file "$ghostty_cfg" "$HOME/.config/ghostty/config"
fi

# Rex reads ~/.config/rex/init.lua. Its other settings are in macOS preferences
# and are handled with the app settings near the end of this script.
if [ -e "$REPO_DIR/config/rex/init.lua" ]; then
  mkdir -p "$HOME/.config/rex"
  link_file "$REPO_DIR/config/rex/init.lua" "$HOME/.config/rex/init.lua"
fi

if [ -e "$REPO_DIR/config/tmux/tmux.conf" ]; then
  link_file "$REPO_DIR/config/tmux/tmux.conf" "$HOME/.tmux.conf"
fi

# --- SSH deploy key + remote ---
#
# The auto-sync agent pushes from launchd with no tty, so it needs a credential
# that never prompts. This uses a passphrase-less key registered as a DEPLOY KEY
# on the dotfiles repo alone — it can't reach any other repo, which keeps this
# repo's automation independent of whatever account-level keys the machine uses
# for everything else.

ssh_key="$HOME/.ssh/id_dotfiles"
repo_slug="eshaan-mehta/dotfiles"
key_title="dotfiles-sync $(hostname -s)"

mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"

if [ -e "$REPO_DIR/.ssh/config" ]; then
  link_file "$REPO_DIR/.ssh/config" "$HOME/.ssh/config"
fi

# Two separate pieces of state, and conflating them is confusing: the key file
# on this disk, and whether its public half is registered on the repo. Report
# them independently.
if [ -f "$ssh_key" ]; then
  _fp=$(ssh-keygen -lf "$ssh_key.pub" 2>/dev/null | awk '{print $2}' || true)
  echo "Key file on this machine: $ssh_key${_fp:+ ($_fp)}"
  if confirm "Regenerate it? The current key stops working until you delete it from $repo_slug and add the new one"; then
    rm -f "$ssh_key" "$ssh_key.pub"
    echo "Generating key file: $ssh_key"
    ssh-keygen -t ed25519 -N "" -C "$key_title" -f "$ssh_key" >/dev/null
  fi
else
  echo "Generating key file: $ssh_key"
  ssh-keygen -t ed25519 -N "" -C "$key_title" -f "$ssh_key" >/dev/null
fi

# Registration is deliberately manual, with no gh option. Any deploy key
# created through the API — gh, a PAT, anything — belongs to the token that
# created it, and GitHub deletes the key when that token is revoked, rotated,
# or de-authorized. A key added in the browser has no owning token and
# outlives all of them.
keys_url="https://github.com/$repo_slug/settings/keys"

# Ask GitHub whether the key actually works, rather than matching a title.
# `ssh -T` always exits non-zero here (GitHub grants no shell), so capture the
# output instead of piping — under pipefail a pipeline would report failure
# even when the check succeeds.
key_authenticates() {
  local out
  out=$(ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
            -o ConnectTimeout=8 -T git@github-dotfiles 2>&1 || true)
  [[ "$out" == *"successfully authenticated"* ]]
}

if key_authenticates; then
  echo "Deploy key authenticates to $repo_slug"
else
  echo "Key is not registered on $repo_slug — auto-sync can commit but not push."
  pbcopy < "$ssh_key.pub"
  echo ""
  echo "Public key copied to the clipboard:"
  echo "  $(cat "$ssh_key.pub")"
  echo ""
  echo "Add deploy key -> paste -> title it \"$key_title\""
  echo "-> tick \"Allow write access\" -> Add key."
  echo ""
  if can_prompt; then
    open "$keys_url"
    confirm "Added it? (no = finish setup and add it later)" y || true
    if key_authenticates; then
      echo "Verified: the key authenticates to $repo_slug"
    else
      echo "Still not authenticating. Add it later at $keys_url" >&2
    fi
  else
    echo "  $keys_url"
  fi
fi

# Point this clone at the alias defined in .ssh/config so it uses the scoped
# key. This lives in .git/config, which isn't tracked — hence doing it here,
# so every machine gets it from bootstrap rather than by hand.
desired_remote="git@github-dotfiles:$repo_slug.git"
current_remote=$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null || true)
if [ "$current_remote" = "$desired_remote" ]; then
  echo "origin already points at the scoped alias"
elif confirm "Change origin from ${current_remote:-unset} to $desired_remote?" y; then
  git remote set-url origin "$desired_remote"
fi

# --- App settings kept in macOS preferences ---
#
# Loop, Homerow, Scroll Reverser and Rex have no config file to symlink, so
# bin/app-prefs.py keeps a copy of their settings in config/app-prefs/ and
# writes it back here. Nothing is asked when the settings already match. A
# machine that has none of them is offered the saved copy by default; a machine
# whose settings differ is asked before they are overwritten, defaulting to no,
# because the local ones may be newer than the copy.
app_prefs="$REPO_DIR/bin/app-prefs.py"
if [ -e "$app_prefs" ] && command -v python3 &>/dev/null; then
  for saved in "$REPO_DIR"/config/app-prefs/*.plist; do
    [ -e "$saved" ] || continue
    domain=$(basename "$saved" .plist)
    read -r prefs_state app_name < <(python3 "$app_prefs" state "$domain" || true) || true
    case "${prefs_state:-}" in
      same)
        echo "$app_name settings: already applied" ;;
      absent)
        if confirm "Apply the saved $app_name settings?" y; then
          python3 "$app_prefs" import "$domain"
        fi ;;
      differs)
        if confirm "$app_name settings here differ from the saved copy. Overwrite them with the saved copy?"; then
          python3 "$app_prefs" import "$domain"
        fi ;;
      *)
        echo "Warning: could not read the saved settings for $domain, skipping" >&2 ;;
    esac
  done
fi

# --- macOS settings ---
macos_script="$REPO_DIR/bin/macos.sh"
if [ "$(uname)" = "Darwin" ] && [ -e "$macos_script" ]; then
  if macos_pending=$(bash "$macos_script" --check); then
    echo "macOS settings: already applied"
  else
    echo "macOS settings that differ from config/macos/defaults.txt:"
    echo "$macos_pending" | sed 's/^/  /'
    if confirm "Apply them (the Dock, Finder and menu bar will restart)?" y; then
      bash "$macos_script"
    fi
  fi
fi

echo "Done."
echo ""
echo "Apply shell changes: source ~/.zshrc"
