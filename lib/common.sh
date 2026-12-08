# Helpers shared by setup.sh and modules/*.sh. Sourced, never run.
# setup.sh sets REPO (the repo root) before it sources this file.

STAMP="$(date +%Y%m%d-%H%M%S)"
NODE_MAJOR="${NODE_MAJOR:-24}"
export PATH="$HOME/.npm-global/bin:$HOME/.local/bin:$HOME/bin:$PATH"

# Print a step line, prefixed with the running module's name.
step() { echo "==> [${MODULE:-setup}] $*"; }

# apt-get install, quiet. The package lists are refreshed once per run.
apt_install() {
  if [ -z "${_APT_UPDATED:-}" ]; then
    sudo apt-get update -qq
    _APT_UPDATED=1
  fi
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@" >/dev/null
}

# Copy repo file $1 to $2 with mode $3. A different file at $2 is backed up
# first; a symlink at $2 (left by an older version of the setup) is replaced.
put() {
  local src="$REPO/$1" dst="$2" mode="$3"
  mkdir -p "$(dirname "$dst")"
  if [ -L "$dst" ]; then
    rm -f "$dst"
  elif [ -e "$dst" ]; then
    cmp -s "$src" "$dst" && return
    mv "$dst" "$dst.bak-$STAMP"
    echo "    backed up $dst -> $dst.bak-$STAMP"
  fi
  install -m "$mode" "$src" "$dst"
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

# Install Node.js from NodeSource if `node` is missing, and point npm's global
# prefix at ~/.npm-global so global installs need no sudo.
ensure_node() {
  if ! command -v node >/dev/null; then
    step "Installing Node.js ${NODE_MAJOR}..."
    curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | sudo -E bash - >/dev/null
    apt_install nodejs
  fi
  [ "$(npm config get prefix)" = "$HOME/.npm-global" ] || npm config set prefix "$HOME/.npm-global"
}

# Enable and start a systemd user timer. Linger keeps user timers running
# when nobody is logged in.
enable_user_timer() {
  loginctl show-user "$USER" -p Linger 2>/dev/null | grep -q yes || sudo loginctl enable-linger "$USER"
  systemctl --user daemon-reload
  systemctl --user enable --now "$1" >/dev/null
}
