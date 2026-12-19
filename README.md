# linux-configs

Setup for Ubuntu boxes that run coding agents (Claude Code, Codex). One entry
point, `setup.sh`, shows a checkbox menu of modules and runs the checked ones.
Every module is safe to re-run.

## Run it

```sh
gh repo clone stanlrt/linux-configs /tmp/lc && /tmp/lc/setup.sh
```

| Command | Does |
|---|---|
| `./setup.sh` | menu, defaults pre-checked |
| `./setup.sh --yes` | no menu, run the defaults |
| `./setup.sh --only shell,cli` | no menu, run these modules |
| `./setup.sh --all` | no menu, run every module |
| `./setup.sh --list` | list modules and defaults, change nothing |
| `./setup.sh --dry-run ...` | print the modules that would run, change nothing |

Without a terminal, the menu is skipped and the defaults run. Without a clone,
for example when the script is piped from `gh api`, it downloads the repo from
`main` first. The repo is private, so that needs `gh` logged in, or a
`GITHUB_TOKEN` variable.

The modules copy every config file into place, so you can delete the clone
afterwards. To pick up config changes, run the setup again. When an installed
file differs from the repo copy, the old file is kept as `<file>.bak-<date>`.

If a module fails, it stops at the failed step, the other modules still run,
and the summary prints the command that re-runs the failed ones.

`setup-lowram-agentic.sh` and `setup-agentic-box.sh` are kept for old
instructions. They run `setup.sh --only lowram` and
`setup.sh --only cli,shell,browser,disk`.

## Modules

They run in this order.

| Module | Default | Installs | Where |
|---|---|---|---|
| `lowram` | on below 16 GB RAM | zswap, swap file, sysctl tuning, earlyoom (see below) | system |
| `cli` | on | `gh`, `rg` (ripgrep), `fd`, `jq`, `htop`, `tmux`, `rsync`, `unzip` | apt; `gh` from GitHub's apt repo |
| `shell` | on | zsh, starship, zsh-autosuggestions, zsh-syntax-highlighting, dotfiles; zsh as login shell | `~/.zshrc`, `~/.zshenv`, `~/.zsh/`, `~/.local/bin` |
| `claude` | on | Claude Code, native installer, only if missing | `~/.local/bin` |
| `codex` | off | Codex CLI | `npm -g` |
| `browser` | on | Google Chrome, `chrome-devtools-axi`, `chrome-devtools-mcp`, the axi agent skill, `chrome-run`, `chrome-reaper` timer | apt, `npm -g`, `~/.agents/skills`, `~/.claude/skills`, `~/bin`, `~/.config/systemd/user` |
| `disk` | on | `clean-caches.sh` (cron, 04:00), `prune-disk` (daily timer) | `~/.local/bin`, crontab, `~/.config/systemd/user` |

The `cli` module installs only generic helpers. Language toolchains are up to
each user. `rg` is a fast `grep -r` and `fd` a simple `find`; both skip what
`.gitignore` lists.

`codex` and `browser` install Node.js from NodeSource if `node` is missing
(`NODE_MAJOR`, default `24`), and set npm's global prefix to `~/.npm-global`,
so global installs need no sudo.

`browser` and `disk` enable systemd linger, so their user timers run when
nobody is logged in. `browser` removes the old `reap-orphan-chrome.sh` cron
job if it finds it, because `chrome-reaper` replaces it.

### Shell

`shell/zshrc` holds settings that suit any box: history, case-insensitive
completion, prefix history search on Up/Down, the usual modifier keys (Ctrl/Alt
+arrows, Home, End, Delete, PageUp/Down, Shift+Tab), Ctrl+X Ctrl+E to edit
the line in $EDITOR, Ctrl+Z to resume a stopped job, autosuggestions, syntax
highlighting, starship, and a fix for a terminal stuck in mouse mode after an
app crash. It also pins `CHROME_DEVTOOLS_AXI_MCP_PATH`, so axi does not resolve
`chrome-devtools-mcp@latest` with npx on every start.

Put settings for one machine in `~/.zshrc.local`. The repo does not track that
file, and `zshrc` sources it just before syntax highlighting.

### chrome-run

`chrome-run <chrome-args...>` starts one headless Chrome with its own profile,
in a systemd scope capped at 1500 MB of RAM with no swap. If Chrome goes over
the cap, systemd kills that scope only, not the box.

### chrome-reaper: when an agent's browser is closed

`chrome-reaper` runs every 15 minutes. It never signals a `claude` process,
and it never closes a browser that an agent is still using: a closed axi
session loses its tabs, logins and page state, and the agent fails or loses
its place. So it decides by **owner**, not by age, wherever it can.

| Process | Closed when | Limit variable |
|---|---|---|
| axi bridge (with its MCP server and Chrome) started by Claude Code | its Claude process has exited | |
| same, Claude still running | it is 48 h old (backstop for forgotten Claude tabs) | `REAP_CHROME_OWNED_MAX_AGE_H` |
| axi bridge with no known owner (Codex, started by hand) | it is 24 h old | `REAP_CHROME_NO_OWNER_MAX_AGE_H` |
| Chrome from `chrome-run` | the owner process in its `owner.pid` file has exited; with no owner file, 10 min once its parent has died, else 24 h. Profile dirs whose Chrome is gone are removed | `REAP_CHROME_NO_OWNER_MAX_AGE_H` |
| `chrome-devtools-mcp` or puppeteer Chrome whose parent died | at once | |
| any other Chrome browser whose parent died (e.g. Playwright) | it is 6 h old | `REAP_CHROME_GRACE` (seconds) |
| `chrome_crashpad_handler` | none of the user's Chrome processes remain, and it is 6 h old | `REAP_CHROME_GRACE` (seconds) |

How it finds the owner: an axi bridge inherits `CLAUDE_PID` from the Claude
Code session that started it. The reaper counts that owner as alive only if
the process is still named `claude` and started before the bridge, so a reused
process ID does not keep a dead session open.

Why not "close after N hours idle": axi records no activity, and CPU time is
no usable signal. An idle minute cost more CPU ticks than an `eval` command.

Change a limit with a drop-in, for example:

```sh
systemctl --user edit chrome-reaper.service
# [Service]
# Environment=REAP_CHROME_OWNED_MAX_AGE_H=72
```

Each kill is logged: `journalctl -t chrome-reaper`.

### Disk upkeep

`clean-caches.sh` runs from cron at 04:00 and logs to
`~/.local/state/clean-caches.log`. It deletes:

- Go build cache files and Node compile cache files older than 3 days
- what `uv cache prune` removes
- the Bun cache, on Sundays
- your own `/tmp` entries older than 3 days, except `*.lock` files,
  `claude-*` and `node-compile-cache`

`prune-disk.sh` runs daily from a systemd user timer. It deletes only what
nothing will use again, and skips anything a running process uses:

- old Claude Code versions in `~/.local/share/claude/versions`
- old Codex releases in `~/.codex/packages`
- old plugin versions in `~/.claude/plugins/cache`, if untouched for 7 days
- `/tmp/puppeteer_dev_chrome_profile-*` folders older than 1 day
- Claude session folders in `/tmp/claude-<uid>/` untouched for 7 days

Preview it without deleting: `PRUNE_DRY=1 ~/.local/bin/prune-disk.sh`. Its log
is `journalctl -t prune-disk`.

### lowram

Tunes a small box for many agents at once. Needs sudo; the GRUB change takes
effect after a reboot.

1. zswap on (zstd, 25% pool), now and in GRUB
2. swap file `/swap.img`, `SWAP_SIZE` (default `8G`)
3. sysctl: swappiness, cache pressure, dirty ratios, inotify limits
4. earlyoom: under memory pressure it kills `chrome`, `node`, `bun`,
   `python3`, `rustc`, `tsc` and `claude` first, and avoids `systemd`,
   `sshd`, shells, `tmux`, `herdr` and `caddy`
5. disables cups, ModemManager and bluetooth
