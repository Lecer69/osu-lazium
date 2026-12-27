# osu-lazium

Install and manage [osu!(lazer)](https://github.com/ppy/osu) on Linux.
Bash script inspired by [osu-winello](https://github.com/NelloKudo/osu-winello).

## Usage

```bash
git clone https://github.com/Lecer69/osu-lazium.git
cd osu-lazium
./osu-lazium.sh --install
```

| Option | Description |
| --- | --- |
| `--install` | Install osu!lazer (choose Lazer or Tachyon), desktop entries and the `osu-lazium` command |
| `--info` | Show install status and paths |
| `--edit-config` | Edit launcher config (env vars, pre-commands) |
| `--update` | Update the osu-lazium script only |
| `--lazer-but-fast` | Download [lazer-but-fast](https://github.com/shavitush/lazer-but-fast) on first run and launch it; checks GitHub for updates before every launch and asks whether to update |
| `--remove` | Uninstall osu!lazer and lazer-but-fast; beatmaps and data are kept |
| `--help` | Show help |

Running `osu-lazium` with no options launches osu!lazer (same launcher as the desktop entry).

`osu-lazium --lazer-but-fast` installs the unofficial lazer-but-fast build alongside osu!lazer
without replacing it, creates an `osu! (lazer-but-fast)` desktop entry, and installs the `osu-lazium`
command if missing. Every launch checks GitHub for a newer release and prompts `[Y/n]` when a
terminal is available; update on the first run is automatic. Both builds share the same launcher
config (`~/.config/osu-lazium/config`).

## Config

`osu-lazium --edit-config` opens `~/.config/osu-lazium/config`. Defaults are in [`config.default`](config.default).

## Paths

| What | Path |
| --- | --- |
| AppImage | `~/.local/share/osu-lazium/osu.AppImage` |
| lazer-but-fast AppImage | `~/.local/share/osu-lazium/lazer-but-fast/lazer-but-fast-x86_64.AppImage` |
| Config | `~/.config/osu-lazium/config` |
| Desktop entries | `/usr/share/applications/osu-lazer.desktop`, `/usr/share/applications/osu-lazer-uri-handler.desktop`, `/usr/share/applications/lazer-but-fast.desktop` |
| osu! data (kept by `--remove`) | `~/.local/share/osu` |

Requires Linux x86_64, `bash`, `curl` and `sudo` (for desktop entries).
The AppImage is run in place and never extracted, so osu!lazer's built-in updater keeps working.
osu!lazer updates itself; `--update` only updates the script.
