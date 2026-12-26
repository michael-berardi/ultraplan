# Privacy

UltraPlan keeps your plan on your machine. It has no telemetry, analytics,
crash reports, accounts or identifiers, and it never calls a model API.

## Network traffic

- **Daily update check.** Only in a terminal, at most once a day, one anonymous
  GET to this repository's public GitHub "latest release" record with the fixed
  User-Agent `ut-todo-update-check`. It sends no identifier, version, usage or
  machine data. It runs in a detached process with a 4-second timeout.
- **Off** in CI, agent shells, pipes and scripts, for `ut-todo json`, with
  `UT_TODO_NO_UPDATE_CHECK=1`, or after `ut-todo update --auto-check off`.
- **Updates.** `ut-todo update` reads the same record when you run it. An
  install, when you confirm one or turned on automatic updates, downloads
  `SHA256SUMS`, the installer and the archive from GitHub and checks them.
- **Installer.** `install.sh` downloads only from the release, and sends nothing.

GitHub sees ordinary download requests (IP address and time). See
[docs/updates.md](docs/updates.md).

## What is written, and for how long

Plan files are plain, unencrypted JSON and Markdown holding the phase names,
task text and block reasons you write. Folders are 0700 and files 0600. To find
the current Claude Code session, the CLI reads the start of the session's local
transcript for its working directory; only a hash is kept, as the folder name.

| Path | Contents | What removes it |
| --- | --- | --- |
| `.steak-pi/todo/<sha256>/todo.json`, `TODO.md` | Your plan | Only you; no plan expires |
| `.steak-pi/todo/<sha256>/.lock` | One writer at a time | The command; a stale one after 30 s |
| `.steak-pi/todo/<sha256>/.clack-*.tmp` | Atomic write staging | The write; a crash leftover after 1 hour, by the next command |
| `<cache>/update.json` | Last check, newest version or failure cause, skipped version, your settings | You, at any time |
| `<cache>/update.log` | Automatic installs only: time and result | `--auto off`, or after 7 days; starts over past 200 KB |
| `<app>/release-<version>/` | The installed program | The next install, or you |
| `<app>/release-<version>.previous` | The release before the last update | A rollback, the new version's first plan command, or the next install |
| `<bin>/ut-todo` | The wrapper that runs the program | You |
| `<tmp>/ultraplan-install.*`, `<tmp>/ut-todo-update.*` | Downloads | The installer or update; a crash leftover after 1 day, by the daily check |

`<cache>` is `~/Library/Caches/ultraplan` on macOS and `~/.cache/ultraplan` (or
`$XDG_CACHE_HOME/ultraplan`) on Linux. `<app>` is `~/.ultraplan/app`, `<bin>` is
`~/.local/bin`, `<tmp>` is the system temp folder.

## Deleting everything

- One plan: remove its `.steak-pi/todo/<sha256>/` folder; all of a project's
  plans: `rm -rf .steak-pi/todo`.
- The program and its state: delete `~/.ultraplan`, `~/.local/bin/ut-todo` and
  `<cache>`.

Keep secrets out of task text: plans are plain text, and a plan you paste into a
prompt becomes part of that prompt.
