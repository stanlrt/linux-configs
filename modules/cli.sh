# Module cli: generic command-line helpers. No language toolchains: those
# are up to each user.

step "Installing ripgrep, fd, jq, htop, tmux, rsync, unzip..."
apt_install ripgrep fd-find jq htop tmux rsync unzip
# Ubuntu names the fd binary `fdfind` (a clash with another package).
if ! command -v fd >/dev/null && command -v fdfind >/dev/null; then
  link "$(command -v fdfind)" "$HOME/.local/bin/fd"
fi

step "Installing GitHub CLI (gh) from GitHub's apt repo (skipped if present)..."
if ! command -v gh >/dev/null; then
  sudo install -d -m 0755 /etc/apt/keyrings
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
  sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
  _APT_UPDATED=   # new source: refresh the package lists
  apt_install gh
fi
gh auth status >/dev/null 2>&1 || echo "    gh is not logged in: run 'gh auth login'"
