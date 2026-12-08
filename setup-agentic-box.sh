#!/usr/bin/env bash
# Set up an agentic dev box: zsh (plugins, starship, aliases) and the
# chrome-devtools-axi browser tool with its Chrome memory cap and reaper.
# Safe to re-run. Run from a clone of this repo: dotfiles are symlinked to it,
# so a later `git pull` updates them.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NODE_MAJOR="${NODE_MAJOR:-24}"
STAMP="$(date +%Y%m%d-%H%M%S)"

# Symlink $1 (repo file) to $2. A real file at $2 is backed up first.
link() {
  local src="$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then return; fi
  if [ -e "$dst" ] && [ ! -L "$dst" ]; then
    mv "$dst" "$dst.bak-$STAMP"
    echo "    backed up $dst -> $dst.bak-$STAMP"
  fi
  ln -sfn "$src" "$dst"
}

echo "==> 1. Installing base packages..."
sudo apt-get update -qq
sudo apt-get install -y -qq zsh git curl jq ca-certificates gnupg cron

echo "==> 2. Installing Node.js ${NODE_MAJOR} (skipped if node exists)..."
if ! command -v node >/dev/null; then
  curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | sudo -E bash -
  sudo apt-get install -y -qq nodejs
fi
npm config set prefix "$HOME/.npm-global"
export PATH="$HOME/.npm-global/bin:$HOME/.local/bin:$HOME/bin:$PATH"

echo "==> 3. Installing Google Chrome (skipped if present)..."
if ! command -v google-chrome >/dev/null; then
  sudo install -d -m 0755 /etc/apt/keyrings
  curl -fsSL https://dl.google.com/linux/linux_signing_key.pub \
    | sudo gpg --dearmor --yes -o /etc/apt/keyrings/google-chrome.gpg
  echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/google-chrome.gpg] https://dl.google.com/linux/chrome/deb/ stable main" \
    | sudo tee /etc/apt/sources.list.d/google-chrome.list >/dev/null
  sudo apt-get update -qq
  sudo apt-get install -y -qq google-chrome-stable
fi

echo "==> 4. Installing chrome-devtools-axi and chrome-devtools-mcp..."
npm install -g --no-fund --no-audit chrome-devtools-axi chrome-devtools-mcp >/dev/null

echo "==> 5. Linking the axi agent skill (from the npm package)..."
AXI_SKILL="$HOME/.npm-global/lib/node_modules/chrome-devtools-axi/skills/chrome-devtools-axi"
if [ -d "$AXI_SKILL" ]; then
  link "$AXI_SKILL" "$HOME/.agents/skills/chrome-devtools-axi"
  link "$HOME/.agents/skills/chrome-devtools-axi" "$HOME/.claude/skills/chrome-devtools-axi"
else
  echo "    WARNING: $AXI_SKILL not found; skill not linked"
fi

echo "==> 6. Installing chrome-run, chrome-reaper and the reaper timer..."
link "$REPO/axi/chrome-run" "$HOME/bin/chrome-run"
link "$REPO/axi/chrome-reaper" "$HOME/bin/chrome-reaper"
link "$REPO/axi/chrome-reaper.service" "$HOME/.config/systemd/user/chrome-reaper.service"
link "$REPO/axi/chrome-reaper.timer" "$HOME/.config/systemd/user/chrome-reaper.timer"
# Linger keeps the user timer running when nobody is logged in.
sudo loginctl enable-linger "$USER"
systemctl --user daemon-reload
systemctl --user enable --now chrome-reaper.timer

echo "==> 7. Installing starship prompt (skipped if present)..."
if ! command -v starship >/dev/null; then
  mkdir -p "$HOME/.local/bin"
  curl -fsSL https://starship.rs/install.sh | sh -s -- -y -b "$HOME/.local/bin" >/dev/null
fi

echo "==> 8. Installing zsh plugins..."
for p in zsh-autosuggestions zsh-syntax-highlighting; do
  if [ -d "$HOME/.zsh/$p/.git" ]; then
    git -C "$HOME/.zsh/$p" pull -q --ff-only
  else
    git clone -q --depth 1 "https://github.com/zsh-users/$p" "$HOME/.zsh/$p"
  fi
done

echo "==> 9. Linking zsh dotfiles..."
link "$REPO/shell/zshrc" "$HOME/.zshrc"
link "$REPO/shell/zshenv" "$HOME/.zshenv"
link "$REPO/shell/aliases.zsh" "$HOME/.zsh/aliases.zsh"

echo "==> 10. Installing the daily cache trim (cron, 04:00)..."
link "$REPO/maint/clean-caches.sh" "$HOME/.local/bin/clean-caches.sh"
mkdir -p "$HOME/.local/state"
CRON_LINE="0 4 * * * $HOME/.local/bin/clean-caches.sh >> $HOME/.local/state/clean-caches.log 2>&1"
if ! crontab -l 2>/dev/null | grep -qF "clean-caches.sh"; then
  { crontab -l 2>/dev/null || true; echo "$CRON_LINE"; } | crontab -
fi

echo "==> 11. Setting zsh as login shell..."
ZSH_BIN="$(command -v zsh)"
if [ "$(getent passwd "$USER" | cut -d: -f7)" != "$ZSH_BIN" ]; then
  sudo chsh -s "$ZSH_BIN" "$USER"
fi

echo "==> Done! Open a new shell. Put machine-specific settings in ~/.zshrc.local."
