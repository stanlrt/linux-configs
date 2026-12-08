#!/usr/bin/env bash
# Daily cache trim; log in ~/.local/state/clean-caches.log
set -u
export PATH="$HOME/.local/bin:$HOME/.npm-global/bin:$HOME/.bun/bin:/usr/local/bin:/usr/bin:/bin"
echo "== $(date -Is) before: $(df -h / | awk 'NR==2{print $4}') free"
# Go marks a cache file when a build uses it (at most hourly), so files older than 2 days are unused
find "$HOME/.cache/go-build" -type f -mtime +3 -delete 2>/dev/null
find /tmp/node-compile-cache -type f -mtime +3 -delete 2>/dev/null
uv cache prune 2>&1 | tail -1
[ "$(date +%u)" = 7 ] && bun pm cache rm 2>&1 | tail -2   # Bun: weekly, Sunday
# /tmp: Ubuntu cleans only at boot; keep flock locks and Claude's live dir
find /tmp -mindepth 1 -maxdepth 1 -user "$(id -u)" -mtime +3 \
  ! -name '*.lock' ! -name 'claude-*' ! -name node-compile-cache -exec rm -rf {} + 2>/dev/null
echo "== after: $(df -h / | awk 'NR==2{print $4}') free"
