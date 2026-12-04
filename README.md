<p align="center">
  <img src="assets/logo.png" width="104" alt="horae logo">
</p>

<p align="center">
  <a href="https://github.com/yaoguohh/horae/releases/latest"><img src="https://img.shields.io/github/v/release/yaoguohh/horae?sort=semver" alt="release"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-blue" alt="platform">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="license"></a>
</p>

# horae

> One TOML recipe + one launchd trigger to unify every "run-a-command-to-update" task on macOS.

**English** · [简体中文](README.zh-CN.md)

`horae` is a tiny update orchestrator for macOS. Package managers each ship their own auto-update story — Homebrew has a tap, npm needs a script, pipx / cargo / gcloud each do their own thing — so you end up with a separate launchd agent, script, and log convention per tool. `horae` replaces all of that with **one `recipes.toml`**: declare each update source once, and a single launchd agent runs them on their own schedules, with unified state, logging, notifications, and a `status` view.

## Why

- **Fragmented today**: each updater = its own agent + script + log path. No single "did it run / what changed / when's next" view.
- **horae**: one config, one trigger, one log, one `status`. Adding a source = adding a `[[step]]`.

## Features

- **Declarative recipe** — every update source is a `[[step]]` in `recipes.toml` (command or shell, cadence, timeout, env).
- **One launchd trigger** — a single LaunchAgent checks every 5 minutes; each source runs on its own `cadence` (anacron-style).
- **Sleep / shutdown catch-up** — due-ness is "time since last success", so overdue sources run on the next wake — no reliance on launchd's own catch-up.
- **Retry, then backoff** — a failed source is retried once at the next check; if it fails again it retries on its cadence, not every tick (no notification spam).
- **Safe subprocess execution** — per-step timeout, process-group kill (no hung interactive updaters), bounded output capture.
- **Unified observability** — per-source state via `status`, plus daily structured logs with stderr tails on failure.
- **Native notifications** — the menu bar app posts macOS notifications; in Settings, choose after every update, only when an update fails (default), or never. Failures play a sound; successes stay quiet.
- **Menu bar app (optional)** — SwiftUI frontend: live progress, per-source status, in-app log viewer, source management, and self-update via [Sparkle](https://sparkle-project.org).
- **Single static binary** — Go, stdlib + one TOML library, ~zero runtime deps. Install once, runs for years.

## Requirements

- **macOS** (uses launchd; Apple Silicon or Intel).
- Build from source: **Go 1.26+**. For development: `golangci-lint` (optional).

## Install

```bash
git clone https://github.com/yaoguohh/horae.git
cd horae
mkdir -p ~/.config/horae
cp recipes.toml.example ~/.config/horae/recipes.toml   # then edit it
make install   # build binary → ~/.local/bin, generate & load the LaunchAgent
```

`make install` substitutes your `$HOME` into the LaunchAgent plist, so it works for any user.

- Stop scheduling: `launchctl bootout gui/$(id -u)/com.user.horae` (the menu bar app then says automatic updates have stopped; `make install` again to resume)
- Remove entirely: `make uninstall`

## Menu bar app

`horae` ships an optional SwiftUI menu bar app — a thin, read-mostly frontend over the same engine and file contract. It shows live progress while updates run, a per-source status popover, an in-app log viewer, source management (add/remove from presets or edit the recipe directly), and owns the native notifications. Press `Esc` (or click outside) to dismiss the popover. The engine and LaunchAgent stay in charge; the app never becomes a hard dependency.

Clicking a notification opens the popover; its "查看日志" (View log) button opens the in-app log at the round the notification reports. SwiftUI's `MenuBarExtra` has no API to open the popover from code, so the app uses [MenuBarExtraAccess](https://github.com/orchetect/MenuBarExtraAccess) (MIT). It and Sparkle are the app's only third-party dependencies.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/screenshot-dark.png">
    <img src="assets/screenshot-light.png" width="344" alt="Horae menu bar app: a source updating, and the status of every source">
  </picture>
</p>

Download `Horae.dmg` from the [latest release](https://github.com/yaoguohh/horae/releases/latest), open it, and drag **Horae** to Applications. The app is ad-hoc signed and not notarized, so let it past Gatekeeper the first time:

- macOS 14: Control-click (or right-click) Horae in Applications, choose Open, then Open again in the dialog.
- macOS 15 and later: right-click → Open no longer does it. Open the app once; after it is blocked, go to System Settings → Privacy & Security and click Open Anyway under Security (it shows for about an hour after the attempt), then confirm with your login password.

After that it opens normally. Or build from source:

```bash
make app           # build Horae.app (release + embedded Sparkle, ad-hoc signed)
make install-app   # build + copy to ~/Applications
```

The app reads and writes the same `~/.config/horae/recipes.toml`, so install the engine (`make install`) too — the app is a frontend, not a replacement.

**Auto-update.** The app updates itself via [Sparkle](https://sparkle-project.org): it checks the appcast in the background and offers a manual check with the "检查新版本" (Check for updates) button at the bottom of Settings. Updates are verified with Sparkle's EdDSA signatures, so no Apple notarization is required.

**Upgrade order.** Let the app update first (Sparkle), then pull the repo and run `make install` again to update the engine and the LaunchAgent. A new app reads files written by an older engine; an older app cannot read the `last-run.json` a newer engine writes.

## Quick start

A minimal `recipes.toml`:

```toml
[defaults]
timeout = "15m"

[[step]]
id      = "homebrew-formula"
label   = "Homebrew"
cadence = "3h"
shell   = "brew update && brew upgrade --formula && brew cleanup -s"

[[step]]
id      = "npm-globals-ncu"
label   = "npm globals"
cadence = "1d"
shell   = "npx npm-check-updates -g -u && npm update -g"
```

```bash
horae run --dry-run   # show what would run, execute nothing
horae run --force     # run everything now
horae status          # last run, result and earliest next run, per source
```

## Commands

| Command | Description |
|---|---|
| `horae run` | Run every due source (this is what launchd calls), then list each source's result, duration and reason, worded like `status` (in Chinese) |
| `horae run --force` | Run all enabled sources now, ignoring cadence |
| `horae run --only a,b` | Run only these sources, ignoring cadence |
| `horae run --skip a,b` | Run all due sources except these |
| `horae run --wait` | If the previous run is still going, wait for it instead of skipping (the menu bar app's manual updates use this) |
| `horae run --dry-run` | Print what would run; execute nothing |
| `horae status` | List each source's last run, result, duration and earliest next run, with a line above the table while an update runs or updates are paused (worded in Chinese, like the menu bar app) |
| `horae status --json` | The same status as JSON (read by the menu bar app) |
| `horae run --config PATH` | Use an alternate recipe path |
| `horae config which <name...>` | Look commands up on the PATH the engine runs sources with; prints `{name: path or null}` (the menu bar app uses it to tell whether a preset can run on this Mac) |
| `horae config list` / `add` / `remove <id>` | Read and write the sources in `recipes.toml` (used by the menu bar app) |

`--only` / `--skip` with an unknown id exits non-zero (catches typos instead of silently doing nothing).

## Configuration

The recipe lives at `~/.config/horae/recipes.toml` (`$XDG_CONFIG_HOME` respected).

| Field | Description |
|---|---|
| `[defaults].timeout` | Default per-step timeout (default `10m`) |
| `[[step]].id` | Unique key; indexes state and logs |
| `[[step]].label` | Display name (defaults to `id`) |
| `[[step]].cadence` | Desired frequency: `s` / `m` / `h` / `d` / `w` (e.g. `3h`, `1d`, `7d`) |
| `[[step]].command` | argv array, no shell (mutually exclusive with `shell`) |
| `[[step]].shell` | Shell snippet, for `&&` / pipes |
| `[[step]].timeout` | Override the default timeout |
| `[[step]].env` | Add / override environment variables (e.g. inject PATH) |
| `[[step]].enabled` | `false` = never run (placeholder); defaults `true` |
| `[[step]].allow_failure` | `true` = a non-zero exit still counts as done: the output is logged, but the source is not marked failed and no failure notification is sent; the log says "失败，已容忍". A timeout, or a command that cannot be found or run (exit 127 / 126), still counts as unsuccessful; defaults `false` |

**PATH note:** launchd runs with a near-empty PATH, and a run started from the menu bar app only has the system dirs. horae fills in whichever standard dirs are missing (`/opt/homebrew/bin`, `/opt/homebrew/sbin`, `/usr/local/bin`, `/usr/bin`, `/bin`, `/usr/sbin`, `/sbin`) and resolves bare commands against that PATH. If a binary lives outside standard dirs (e.g. `~/.local/bin`, `~/.cargo/bin`), use an absolute path or set the step's `env.PATH`.

| Purpose | Path |
|---|---|
| Config | `~/.config/horae/recipes.toml` |
| State (status source) | `~/.local/state/horae/state.toml` |
| Run logs (daily) | `~/Library/Logs/horae/run-YYYYMMDD.log` |
| Binary / agent | `~/.local/bin/horae` / `~/Library/LaunchAgents/com.user.horae.plist` |

## How it works

Trigger frequency and "should this source run" are decoupled:

- A single LaunchAgent wakes `horae run` every 5 minutes (`StartInterval 300`). The installed `~/Library/LaunchAgents/com.user.horae.plist` decides: v0.1.2 and earlier installed an hourly one; run `make install` again to get the current template.
- For each step, horae checks `now - last_success >= cadence`. A check with nothing due reads the state and exits; a `cadence = "3h"` source still runs roughly every 3h although the check comes every 5 minutes.
- Because due-ness is based on *time since last success* (anacron-style, not a fixed wall-clock time), a machine that slept or was powered off simply runs overdue sources on the next wake — catch-up needs no special scheduler support.
- A single-instance file lock prevents overlapping runs; a contended run exits cleanly and is not counted as a failure.

Inspired by [topgrade](https://github.com/topgrade-rs/topgrade) (step + summary model) and `anacron` (cadence + catch-up via a last-run timestamp).

## Migrating from homebrew-autoupdate

```bash
# After horae is installed and verified to take over:
brew autoupdate delete
brew untap homebrew/autoupdate   # `delete` removes the agent but NOT the tap; a leftover tap breaks `brew update`
```

## Development

```bash
make check   # go vet + golangci-lint + go test + the menu bar app's swift test
make fmt     # gofumpt + goimports
```

Architecture notes: [docs/design.md](docs/design.md).

## License

[MIT](LICENSE).
