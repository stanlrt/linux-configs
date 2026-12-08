# Module shell: zsh with plugins, starship prompt, dotfiles, login shell.

step "Installing zsh..."
apt_install zsh

step "Installing starship prompt (skipped if present)..."
if ! command -v starship >/dev/null; then
  mkdir -p "$HOME/.local/bin"
  curl -fsSL https://starship.rs/install.sh | sh -s -- -y -b "$HOME/.local/bin" >/dev/null
fi

step "Installing zsh plugins..."
for p in zsh-autosuggestions zsh-syntax-highlighting; do
  if [ -d "$HOME/.zsh/$p/.git" ]; then
    git -C "$HOME/.zsh/$p" pull -q --ff-only
  else
    git clone -q --depth 1 "https://github.com/zsh-users/$p" "$HOME/.zsh/$p"
  fi
done

step "Installing zsh dotfiles..."
put shell/zshrc "$HOME/.zshrc" 644
put shell/zshenv "$HOME/.zshenv" 644
put shell/aliases.zsh "$HOME/.zsh/aliases.zsh" 644

step "Setting zsh as login shell..."
ZSH_BIN="$(command -v zsh)"
if [ "$(getent passwd "$USER" | cut -d: -f7)" != "$ZSH_BIN" ]; then
  sudo chsh -s "$ZSH_BIN" "$USER"
fi
