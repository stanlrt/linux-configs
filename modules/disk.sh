# Module disk: daily disk upkeep. clean-caches.sh trims regenerable caches
# (cron, 04:00); prune-disk.sh deletes old tool versions and stale /tmp
# leftovers (systemd user timer, daily). See README.md for what each deletes.

step "Installing cron, bc, jq..."
apt_install cron bc jq

step "Installing clean-caches.sh (cron, 04:00)..."
put maint/clean-caches.sh "$HOME/.local/bin/clean-caches.sh" 755
mkdir -p "$HOME/.local/state"
CRON_LINE="0 4 * * * $HOME/.local/bin/clean-caches.sh >> $HOME/.local/state/clean-caches.log 2>&1"
if ! crontab -l 2>/dev/null | grep -qF "clean-caches.sh"; then
  { crontab -l 2>/dev/null || true; echo "$CRON_LINE"; } | crontab -
fi

step "Installing prune-disk (daily timer)..."
put maint/prune-disk.sh "$HOME/.local/bin/prune-disk.sh" 755
put maint/prune-disk.service "$HOME/.config/systemd/user/prune-disk.service" 644
put maint/prune-disk.timer "$HOME/.config/systemd/user/prune-disk.timer" 644
enable_user_timer prune-disk.timer
