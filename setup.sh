#!/usr/bin/env bash
# Set up an Ubuntu box for coding agents. Shows a checkbox menu of modules,
# then runs the chosen ones in a fixed order. Every module is safe to re-run.
#
#   ./setup.sh                    menu (defaults pre-checked)
#   ./setup.sh --yes              no menu, run the defaults
#   ./setup.sh --only shell,cli   no menu, run these modules
#   ./setup.sh --all              no menu, run every module
#   ./setup.sh --list             list modules and defaults, change nothing
#   ./setup.sh --dry-run ...      print the modules that would run, change nothing
#
# Without a clone (for example piped from `gh api`), the script downloads the
# repo from GitHub first. The repo is private: that needs `gh` logged in, or
# the GITHUB_TOKEN variable.
set -euo pipefail

GH_REPO="stanlrt/linux-configs"

# --- Bootstrap: make sure the whole repo is on disk -------------------------
REPO=""
[ -n "${BASH_SOURCE[0]:-}" ] && REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -z "$REPO" ] || [ ! -f "$REPO/lib/common.sh" ]; then
  tmp="$(mktemp -d)"
  echo "==> Downloading $GH_REPO (main) to $tmp..."
  if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
    gh api "repos/$GH_REPO/tarball/main" > "$tmp/repo.tgz"
  elif [ -n "${GITHUB_TOKEN:-}" ]; then
    curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" \
      "https://api.github.com/repos/$GH_REPO/tarball/main" -o "$tmp/repo.tgz"
  else
    echo "ERROR: cannot download $GH_REPO. Run setup.sh from a clone," >&2
    echo "       log in with 'gh auth login', or set GITHUB_TOKEN." >&2
    exit 1
  fi
  tar -xzf "$tmp/repo.tgz" -C "$tmp" --strip-components=1
  # Give the menu the terminal back: stdin may be the pipe this script came from.
  # -r is not enough: /dev/tty exists but cannot be opened without a terminal.
  if (exec </dev/tty) 2>/dev/null; then exec bash "$tmp/setup.sh" "$@" </dev/tty; fi
  exec bash "$tmp/setup.sh" "$@"
fi

# shellcheck source=lib/common.sh
. "$REPO/lib/common.sh"

# --- Modules: name, default (on/off), description. Runs in this order. -----
mem_gb=$(awk '/^MemTotal/{print int($2/1048576)}' /proc/meminfo)
lowram_default=off; [ "$mem_gb" -lt 16 ] && lowram_default=on
MODULES=(
  "lowram   $lowram_default Low-RAM tuning: zswap, swap file, sysctl, earlyoom (sudo; GRUB change needs a reboot)"
  "cli      on  Generic CLI helpers: gh, ripgrep (rg), fd, jq, htop, tmux, rsync, unzip"
  "shell    on  zsh, plugins, starship prompt, dotfiles, zsh as login shell"
  "claude   on  Claude Code (native installer)"
  "codex    off OpenAI Codex CLI (npm; installs Node.js if missing)"
  "browser  on  Chrome + chrome-devtools-axi for agents, chrome-run, chrome-reaper timer"
  "disk     on  Disk upkeep: clean-caches.sh (cron 04:00), prune-disk (daily timer)"
)
mod_name()    { local n d x; read -r n d x <<<"$1"; echo "$n"; }
mod_default() { local n d x; read -r n d x <<<"$1"; echo "$d"; }
mod_desc()    { local n d x; read -r n d x <<<"$1"; echo "$x"; }

usage() { sed -n '2,15p' "$REPO/setup.sh" | sed 's/^# \{0,1\}//'; }

# --- Arguments -------------------------------------------------------------
mode=menu only="" dry=0
while [ $# -gt 0 ]; do
  case "$1" in
    --yes|-y) mode=defaults ;;
    --all) mode=all ;;
    --only) mode=only; only="${2:?--only needs a comma-separated module list}"; shift ;;
    --only=*) mode=only; only="${1#--only=}" ;;
    --list) mode=list ;;
    --dry-run) dry=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if [ "$mode" = list ]; then
  for m in "${MODULES[@]}"; do printf '  %-8s [%-3s] %s\n' "$(mod_name "$m")" "$(mod_default "$m")" "$(mod_desc "$m")"; done
  exit 0
fi

# The menu needs a terminal. Without one, fall back to the defaults.
if [ "$mode" = menu ] && ! { [ -t 0 ] && [ -t 1 ]; }; then
  echo "==> No terminal: running the default modules (see --list)."
  mode=defaults
fi
if [ "$mode" = menu ] && ! command -v whiptail >/dev/null; then
  apt_install whiptail
fi

selected=()
case "$mode" in
  all) for m in "${MODULES[@]}"; do selected+=("$(mod_name "$m")"); done ;;
  defaults) for m in "${MODULES[@]}"; do [ "$(mod_default "$m")" = on ] && selected+=("$(mod_name "$m")"); done ;;
  only)
    IFS=, read -ra want <<<"$only"
    for w in "${want[@]}"; do
      [ -f "$REPO/modules/$w.sh" ] || { echo "Unknown module: $w (see --list)" >&2; exit 2; }
    done
    # Keep the fixed order, whatever order --only used.
    for m in "${MODULES[@]}"; do
      for w in "${want[@]}"; do [ "$(mod_name "$m")" = "$w" ] && selected+=("$w"); done
    done ;;
  menu)
    args=()
    for m in "${MODULES[@]}"; do args+=("$(mod_name "$m")" "$(mod_desc "$m")" "$(mod_default "$m")"); done
    choice=$(whiptail --title "Agentic box setup" --separate-output --checklist \
      "Space toggles a module, Enter runs the checked ones.\nAll modules are safe to re-run. This box: ${mem_gb} GB RAM." \
      20 110 ${#MODULES[@]} "${args[@]}" 3>&1 1>&2 2>&3) || { echo "Cancelled."; exit 1; }
    while read -r w; do [ -n "$w" ] && selected+=("$w"); done <<<"$choice" ;;
esac

[ ${#selected[@]} -gt 0 ] || { echo "No module selected."; exit 0; }
echo "==> Modules: ${selected[*]}"
[ "$dry" = 1 ] && exit 0

# --- Run -------------------------------------------------------------------
sudo -v   # ask for the sudo password once, up front
apt_install git curl ca-certificates gnupg
export REPO _APT_UPDATED

failed=()
for MODULE in "${selected[@]}"; do
  # Each module runs in its own bash with -e, so a failed step stops that
  # module only. (A subshell would not do: -e is ignored inside an `if`.)
  if ! MODULE="$MODULE" bash -euo pipefail -c '. "$REPO/lib/common.sh"; . "$REPO/modules/$MODULE.sh"'; then
    echo "!!  [$MODULE] failed" >&2
    failed+=("$MODULE")
  fi
done

echo
if [ ${#failed[@]} -gt 0 ]; then
  echo "==> Done with errors. Failed: ${failed[*]}. Fix the cause and re-run: ./setup.sh --only $(IFS=,; echo "${failed[*]}")"
  exit 1
fi
echo "==> Done. Open a new shell. Put machine-specific shell settings in ~/.zshrc.local."
