#!/usr/bin/env bash
# Set up an agentic dev box: zsh (plugins, starship, aliases) and the
# chrome-devtools-axi browser tool with its Chrome memory cap and reaper.
# Safe to re-run. Config files are copied into place, so the repo clone can be
# deleted afterwards. They come from the clone next to this script if there is
# one, else from GitHub (main). The repo is private: the download uses `gh`
# when it is logged in, else the GITHUB_TOKEN variable.
#   gh repo clone stanlrt/linux-configs /tmp/lc && /tmp/lc/setup-agentic-box.sh
# Re-run the script to pick up config changes.
set -euo pipefail

GH_REPO="stanlrt/linux-configs"
REPO=""
[ -n "${BASH_SOURCE[0]:-}" ] && REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NODE_MAJOR="${NODE_MAJOR:-24}"
STAMP="$(date +%Y%m%d-%H%M%S)"

# Copy repo file $1 to $2 with mode $3. A different file at $2 is backed up
# first; a symlink at $2 (left by an older version of this script) is replaced.
put() {
  local rel="$1" dst="$2" mode="$3" tmp
  tmp="$(mktemp)"
  if [ -n "$REPO" ] && [ -f "$REPO/$rel" ]; then
    cp "$REPO/$rel" "$tmp"
  elif command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
    gh api -H "Accept: application/vnd.github.raw" "repos/$GH_REPO/contents/$rel" >"$tmp"
  elif [ -n "${GITHUB_TOKEN:-}" ]; then
    curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" \
      -H "Accept: application/vnd.github.raw" \
      "https://api.github.com/repos/$GH_REPO/contents/$rel" -o "$tmp"
  else
    echo "ERROR: cannot read $rel. Run the script from a clone of $GH_REPO," >&2
    echo "       log in with 'gh auth login', or set GITHUB_TOKEN." >&2
    rm -f "$tmp"; exit 1
  fi
  mkdir -p "$(dirname "$dst")"
  if [ -L "$dst" ]; then
    rm -f "$dst"
  elif [ -e "$dst" ]; then
    if cmp -s "$tmp" "$dst"; then rm -f "$tmp"; return; fi
    mv "$dst" "$dst.bak-$STAMP"
    echo "    backed up $dst -> $dst.bak-$STAMP"
  fi
  install -m "$mode" "$tmp" "$dst"
  rm -f "$tmp"
}

# Symlink $1 to $2. A real file at $2 is backed up first.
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
sudo apt-get install -y -qq zsh git curl jq ca-certificates gnupg cron bc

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
put axi/chrome-run "$HOME/bin/chrome-run" 755
put axi/chrome-reaper "$HOME/bin/chrome-reaper" 755
put axi/chrome-reaper.service "$HOME/.config/systemd/user/chrome-reaper.service" 644
put axi/chrome-reaper.timer "$HOME/.config/systemd/user/chrome-reaper.timer" 644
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

echo "==> 9. Installing zsh dotfiles..."
put shell/zshrc "$HOME/.zshrc" 644
put shell/zshenv "$HOME/.zshenv" 644
put shell/aliases.zsh "$HOME/.zsh/aliases.zsh" 644

echo "==> 10. Installing disk upkeep: cache trim (cron, 04:00) and prune-disk (daily timer)..."
put maint/clean-caches.sh "$HOME/.local/bin/clean-caches.sh" 755
mkdir -p "$HOME/.local/state"
CRON_LINE="0 4 * * * $HOME/.local/bin/clean-caches.sh >> $HOME/.local/state/clean-caches.log 2>&1"
if ! crontab -l 2>/dev/null | grep -qF "clean-caches.sh"; then
  { crontab -l 2>/dev/null || true; echo "$CRON_LINE"; } | crontab -
fi
put maint/prune-disk.sh "$HOME/.local/bin/prune-disk.sh" 755
put maint/prune-disk.service "$HOME/.config/systemd/user/prune-disk.service" 644
put maint/prune-disk.timer "$HOME/.config/systemd/user/prune-disk.timer" 644
systemctl --user daemon-reload
systemctl --user enable --now prune-disk.timer
# chrome-reaper (step 6) replaced the old reap-orphan-chrome.sh cron job.
if crontab -l 2>/dev/null | grep -qF "reap-orphan-chrome.sh"; then
  crontab -l | { grep -vF "reap-orphan-chrome.sh" || true; } | crontab -
  rm -f "$HOME/.local/bin/reap-orphan-chrome.sh"
  echo "    removed old reap-orphan-chrome.sh cron job"
fi

echo "==> 11. Setting zsh as login shell..."
ZSH_BIN="$(command -v zsh)"
if [ "$(getent passwd "$USER" | cut -d: -f7)" != "$ZSH_BIN" ]; then
  sudo chsh -s "$ZSH_BIN" "$USER"
fi

echo "==> Done! Open a new shell. Put machine-specific settings in ~/.zshrc.local."
