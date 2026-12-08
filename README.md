# linux-configs

Setup scripts for Ubuntu boxes that run coding agents (Claude Code, Codex).
Both scripts are safe to re-run.

| Script | What it sets up | Needs sudo |
|---|---|---|
| `setup-lowram-agentic.sh` | Memory tuning for small boxes: zswap, swap file, sysctl, earlyoom | yes |
| `setup-agentic-box.sh` | zsh shell, the axi browser tool, Chrome cleanup, disk upkeep | yes (apt, chsh, linger) |

## setup-agentic-box.sh

### Run it

```sh
gh repo clone stanlrt/linux-configs /tmp/lc && /tmp/lc/setup-agentic-box.sh
```

The script copies every config file into place, so you can delete the clone
afterwards. Without a clone next to it, the script downloads the files from
`main`. The repo is private, so the download needs `gh` logged in, or a
`GITHUB_TOKEN` variable.

To pick up config changes, run the script again. When an installed file
differs from the repo copy, the script keeps the old file as
`<file>.bak-<date>` before it replaces it.

Variables: `NODE_MAJOR` (default `24`) picks the Node.js version installed
when `node` is missing.

### What it installs

| Step | Installs | Where |
|---|---|---|
| 1 | `zsh git curl jq ca-certificates gnupg cron bc` | apt |
| 2 | Node.js from NodeSource, only if `node` is missing; npm global prefix | `~/.npm-global` |
| 3 | Google Chrome, only if missing | apt |
| 4 | `chrome-devtools-axi`, `chrome-devtools-mcp` | `npm -g` |
| 5 | axi agent skill, linked from the npm package | `~/.agents/skills`, `~/.claude/skills` |
| 6 | `chrome-run`, `chrome-reaper`, reaper timer (every 15 min) | `~/bin`, `~/.config/systemd/user` |
| 7 | starship prompt, only if missing | `~/.local/bin` |
| 8 | zsh-autosuggestions, zsh-syntax-highlighting | `~/.zsh/` |
| 9 | `zshrc`, `zshenv`, `aliases.zsh` | `~/.zshrc`, `~/.zshenv`, `~/.zsh/aliases.zsh` |
| 10 | `clean-caches.sh` (cron, 04:00), `prune-disk` (daily timer) | `~/.local/bin`, crontab, `~/.config/systemd/user` |
| 11 | zsh as login shell | `chsh` |

Step 6 also enables systemd linger, so the user timers run when nobody is
logged in. Step 10 removes the old `reap-orphan-chrome.sh` cron job if it
finds it, because `chrome-reaper` replaces it.

### Shell

`shell/zshrc` holds settings that suit any box: history, case-insensitive
completion, prefix history search on Up/Down, autosuggestions, syntax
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
| Chrome from `chrome-run` | the owner process in its `owner.pid` file has exited; 24 h if there is no owner file | `REAP_CHROME_NO_OWNER_MAX_AGE_H` |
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

## setup-lowram-agentic.sh

Tunes a small box for many agents at once:

1. zswap on (zstd, 25% pool), now and in GRUB
2. swap file `/swap.img`, `SWAP_SIZE` (default `8G`)
3. sysctl: swappiness, cache pressure, dirty ratios, inotify limits
4. earlyoom: under memory pressure it kills `chrome`, `node`, `bun`,
   `python3`, `rustc`, `tsc` and `claude` first, and avoids `systemd`,
   `sshd`, shells, `tmux`, `herdr` and `caddy`
5. disables cups, ModemManager and bluetooth
