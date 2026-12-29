# tressa

Personal dotfiles repository for macOS.

## Setup

```bash
make symbolic_links
```

This creates symbolic links from `dotfiles/` to your home directory. Existing files are backed up to `~/.dotbackup`.

On a new Mac (with Homebrew installed), open a new terminal so `.zshenv` puts the mise shims on `PATH`, then:

```bash
brew bundle --global  # everything in ~/.Brewfile, including mise
mise install          # Node.js / pnpm / yarn from ~/.config/mise/config.toml
```

## Structure

```
dotfiles/           # Configuration files to be symlinked
  .atuin/           # Atuin shell history settings and theme (the key and history stay out)
  .Brewfile         # Homebrew packages
  .claude/          # Claude Code settings and statusline script
  .config/micro/    # micro editor settings and key bindings
  .config/mise/     # mise global tool versions (Node.js / pnpm / yarn)
  .config/rex/      # Rex terminal key bindings, file tree, diff totals and Claude Code session titles on tab names
  .gitconfig        # Git configuration
  .gitignore_global
  .gnupg/           # gpg-agent settings (pinentry-mac for signed commits)
  .warp/            # Warp terminal settings
  .zprofile         # Zsh login profile
  .zshenv           # Zsh environment variables
  .zshrc            # Zsh configuration
.bin/               # Setup scripts
.github/workflows/  # CI workflows
```

## Brewfile

The `brew` function in `.zshrc` automatically runs `brew bundle dump --global --force --no-vscode --no-npm` after `brew install/uninstall/tap/untap`, keeping `~/.Brewfile` up to date.

## CI

GitHub Actions runs on every push:
- **Lint**: shellcheck for shell scripts
- **Symlink Test**: Verify symlink creation
- **Brewfile Check**: Validate Brewfile syntax
- **YAML Validation**: Validate YAML files
