#!/usr/bin/env bash
# Prune old versions that auto-updaters leave behind, plus stale /tmp leftovers.
#
# Only deletes things nothing will ever use again. Never touches caches that
# regenerate on demand (uv, npm, pnpm, node-compile-cache, cargo target/).
#
# Arms:
#   A. Claude Code native versions (~/.local/share/claude/versions): keep the
#      ~/.local/bin/claude target and any version a running process executes.
#      0-byte files are failed-download stubs and always go.
#   B. Codex releases (~/.codex/packages/*/releases): keep each package's
#      `current` target and any release a running process executes.
#   C. Plugin cache (~/.claude/plugins/cache/<market>/<plugin>/<ver>): keep the
#      installPath from installed_plugins.json, any version in a running
#      process's args (cca passes --plugin-dir), and anything touched < 7 days.
#   D. /tmp/puppeteer_dev_chrome_profile-*: older than 1 day and not in use.
#   E. /tmp/claude-$UID/<project>/<session>: untouched for 7 days.
#
# PRUNE_DRY=1 prints what would be deleted and deletes nothing.
# Installed by setup.sh (module disk) with the systemd user timer prune-disk.timer
# (daily, Persistent=true).
set -uo pipefail

DRY="${PRUNE_DRY:-0}"
total=0

# Everything running processes reference: executables and full command lines.
IN_USE=$( { ls -l /proc/[0-9]*/exe 2>/dev/null | sed -n 's/.* -> //p'; ps -eo args=; } | sort -u )
in_use() { grep -qF -- "$1" <<<"$IN_USE"; }

prune() { # path reason
  local p="$1" why="$2" sz
  sz=$(du -sb -- "$p" 2>/dev/null | cut -f1); sz=${sz:-0}
  total=$(( total + sz ))
  if [ "$DRY" = 1 ]; then
    printf '%8.1fM  %s  (%s)\n' "$(echo "$sz/1048576" | bc -l)" "$p" "$why"
  else
    rm -rf -- "$p" && logger -t prune-disk "deleted $p ($why, $sz bytes)"
  fi
}

# A. Claude Code versions
vdir="$HOME/.local/share/claude/versions"
if cur=$(readlink -f "$HOME/.local/bin/claude" 2>/dev/null) && [ -d "$vdir" ]; then
  for f in "$vdir"/*; do
    [ -e "$f" ] || continue
    if [ ! -s "$f" ]; then prune "$f" "empty stub"; continue; fi
    [ "$f" = "$cur" ] && continue
    in_use "$f" && continue
    prune "$f" "old claude version"
  done
fi

# B. Codex releases
for pkg in "$HOME"/.codex/packages/*/; do
  cur=$(readlink -f "$pkg/current" 2>/dev/null) || continue
  for r in "$pkg"releases/*/; do
    r=${r%/}
    [ "$r" = "$cur" ] && continue
    in_use "$r" && continue
    prune "$r" "old codex release"
  done
done

# C. Plugin cache
cache="$HOME/.claude/plugins/cache"
installed="$HOME/.claude/plugins/installed_plugins.json"
if [ -d "$cache" ] && [ -f "$installed" ] && command -v jq >/dev/null; then
  KEEP=$(jq -r '.plugins[][].installPath' "$installed" 2>/dev/null) || KEEP=""
  # Only prune when the installed list parsed; an empty list would delete all.
  if [ -n "$KEEP" ]; then
    for v in "$cache"/*/*/*/; do
      v=${v%/}
      grep -qxF -- "$v" <<<"$KEEP" && continue
      in_use "$v" && continue
      [ -n "$(find "$v" -maxdepth 0 -mtime -7 2>/dev/null)" ] && continue
      prune "$v" "old plugin version"
    done
  fi
fi

# D. Stale puppeteer profiles
for d in /tmp/puppeteer_dev_chrome_profile-*; do
  [ -d "$d" ] && [ -O "$d" ] || continue
  [ -n "$(find "$d" -maxdepth 0 -mtime -1 2>/dev/null)" ] && continue
  in_use "$d" && continue
  prune "$d" "stale puppeteer profile"
done

# E. Old Claude session scratch
for d in /tmp/claude-"$(id -u)"/*/*/; do
  d=${d%/}
  [ -d "$d" ] || continue
  [ -n "$(find "$d" -newermt '-7 days' -print -quit 2>/dev/null)" ] && continue
  # bundled-skills/<ver> is read by running sessions of that Claude version.
  case "$d" in */bundled-skills/*) in_use "claude/versions/${d##*/}" && continue ;; esac
  prune "$d" "old session scratch"
done

msg=$(printf 'freed %.2fG' "$(echo "$total/1073741824" | bc -l)")
if [ "$DRY" = 1 ]; then echo "would have $msg"; else logger -t prune-disk "$msg"; fi
exit 0
