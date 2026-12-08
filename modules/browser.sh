# Module browser: Google Chrome and chrome-devtools-axi for agents, plus
# chrome-run (memory-capped headless Chrome) and the chrome-reaper timer.
# See README.md for when chrome-reaper closes a browser.

ensure_node

step "Installing Google Chrome (skipped if present)..."
if ! command -v google-chrome >/dev/null; then
  sudo install -d -m 0755 /etc/apt/keyrings
  curl -fsSL https://dl.google.com/linux/linux_signing_key.pub \
    | sudo gpg --dearmor --yes -o /etc/apt/keyrings/google-chrome.gpg
  echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/google-chrome.gpg] https://dl.google.com/linux/chrome/deb/ stable main" \
    | sudo tee /etc/apt/sources.list.d/google-chrome.list >/dev/null
  _APT_UPDATED=   # new source: refresh the package lists
  apt_install google-chrome-stable
fi

step "Installing or updating chrome-devtools-axi and chrome-devtools-mcp..."
npm install -g --no-fund --no-audit chrome-devtools-axi chrome-devtools-mcp >/dev/null

step "Linking the axi agent skill (from the npm package)..."
AXI_SKILL="$HOME/.npm-global/lib/node_modules/chrome-devtools-axi/skills/chrome-devtools-axi"
if [ -d "$AXI_SKILL" ]; then
  link "$AXI_SKILL" "$HOME/.agents/skills/chrome-devtools-axi"
  link "$HOME/.agents/skills/chrome-devtools-axi" "$HOME/.claude/skills/chrome-devtools-axi"
else
  echo "    WARNING: $AXI_SKILL not found; skill not linked"
fi

step "Installing chrome-run, chrome-reaper and the reaper timer..."
put axi/chrome-run "$HOME/bin/chrome-run" 755
put axi/chrome-reaper "$HOME/bin/chrome-reaper" 755
put axi/chrome-reaper.service "$HOME/.config/systemd/user/chrome-reaper.service" 644
put axi/chrome-reaper.timer "$HOME/.config/systemd/user/chrome-reaper.timer" 644
enable_user_timer chrome-reaper.timer

# chrome-reaper replaced the old reap-orphan-chrome.sh cron job.
if crontab -l 2>/dev/null | grep -qF "reap-orphan-chrome.sh"; then
  crontab -l | { grep -vF "reap-orphan-chrome.sh" || true; } | crontab -
  rm -f "$HOME/.local/bin/reap-orphan-chrome.sh"
  echo "    removed old reap-orphan-chrome.sh cron job"
fi
