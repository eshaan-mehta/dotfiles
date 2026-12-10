# dotfiles

Shell, git, Neovim, terminal, app and macOS settings for a Mac. `bootstrap.sh` installs them.

## Set up a new machine

1. Clone the repo:
   `git clone https://github.com/eshaan-mehta/dotfiles.git ~/dotfiles`
2. Run the setup script:
   `cd ~/dotfiles && ./bootstrap.sh`

The script asks before each optional step. You can run it again safely.

The script does these steps:
- It installs the packages in `Brewfile`.
- It offers these apps: Ghostty, cmux, VS Code, Scroll Reverser, Rex, Tailscale, Loop, Homerow, superwhisper, Obsidian and Vorssaint.
- It offers Claude Code and the Ollama model for commit messages.
- It installs the auto-sync LaunchAgent (`install.sh`).
- It links the shell and git dotfiles into `~`.
- It links the config for Neovim (LazyVim), Ghostty, Rex and tmux.
- It applies the saved settings for Loop, Homerow, Scroll Reverser and Rex.
- It applies the macOS settings in `config/macos/defaults.txt`.

## App settings

Loop, Homerow, Scroll Reverser and Rex keep their settings in macOS preferences.
The repo has a copy of these settings in `config/app-prefs/`.
The copy does not update automatically.

After you change a setting in one of these apps, save it:

    python3 bin/app-prefs.py export

## macOS settings

`config/macos/defaults.txt` lists the settings. To add a setting, add a line to this file.

- `bin/macos.sh --check` shows the settings that are different on this machine.
- `bin/macos.sh` applies the settings.

## Config for one machine

Put the config for one machine in `~/.zshrc.local`. The repo does not track this file.

## Auto-sync

Auto-sync commits and pushes a change after you save it.
It does not pull. To get the changes from a different machine, pull them manually:

    git -C ~/dotfiles pull --rebase

The log has one line for each commit, push and failure.

- To verify that the agent is loaded: `launchctl list | grep dotfiles-sync`
- To read the log: `tail ~/Library/Logs/dotfiles-sync.log`
