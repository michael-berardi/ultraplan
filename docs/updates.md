# Updates

<!-- update-contract: v1 -->

`ut-todo` tells you when a newer release exists and updates in one step.
Automatic installs happen only if you turn them on.

## The notice

On a terminal, after your command finishes, `ut-todo` may print two lines on
stderr (the second one dimmed):

```text
ut-todo 0.6.0 available (you have 0.5.0) · run: ut-todo update
turn on automatic updates: ut-todo update --auto on · skip: ut-todo update --skip
```

It shows at most once a day per version. It never appears in `ut-todo json`
output, in pipes or scripts, in CI, or in agent shells.

## Commands

```sh
ut-todo update                    # show what is new, then install it
ut-todo update --check            # report only: exit 0 up to date, 10 update available, 1 check failed
ut-todo update --skip             # hide this version's notice until a newer release
ut-todo update --auto on|off|status        # install updates automatically (off by default)
ut-todo update --auto-check on|off|status  # the daily check (on by default)
ut-todo update --rollback         # restore the release from before the last update
```

`ut-todo update` shows the current and new versions and the first lines of
the release notes. On a terminal it asks `Install <new> now? [Y/n]`, and after
the first successful install `Install future updates automatically? [y/N]`;
the answer is remembered and not asked again. Run from a script, it installs
without asking.

With automatic updates on, the daily check installs a new release in a detached
process; the new version runs from your next command. If that install fails,
the current version keeps working and the cause is written to `update.log`.

## How it installs

`ut-todo update` downloads the release's `SHA256SUMS` and `install.sh`, refuses
to go on if the installer's SHA-256 does not match, then runs it. The installer
fetches the platform archive (`ut-todo-<version>-macos-arm64.tar.gz` on macOS
(Apple Silicon), or `ut-todo-<version>-linux-<arch>.tar.gz` on Linux), checks
its SHA-256 before changing anything, switches the `ut-todo` wrapper to the new
release and keeps the replaced one for rollback. Releases also include a legacy
`ut-todo-darwin-arm64` binary solely for backward compatibility with pre-1.1.0
installers. A copy you built yourself is never overwritten: update the checkout
and build it again.

`ut-todo update --rollback` puts the previous release back and skips the newer
one. The rollback copy is deleted once the new version has completed a plan
command, or by the next install.

## Privacy and files

The check is one anonymous HTTPS GET (through `curl`) to the public GitHub
"latest release" record of this repository, with the fixed User-Agent
`ut-todo-update-check`. It sends no identifier, version, usage or machine data.
It runs at most once every 24 hours, in a detached process with a 4-second
timeout, so a command never waits for it. A failed check is recorded with its
cause and is not retried until the next day. Drafts, prereleases and tags that
are not `x.y.z` are ignored.

It is off when output is not a terminal, when `CI` is set, in agent shells, with
`ut-todo update --auto-check off`, or with `UT_TODO_NO_UPDATE_CHECK=1`.

All update state lives in one folder: `~/Library/Caches/ultraplan` (macOS),
`$XDG_CACHE_HOME/ultraplan` or `~/.cache/ultraplan` (Linux). It holds
`update.json` (mode 0600) and, only with automatic updates on, `update.log`
(kept small; `--auto off` removes it). Downloads go to a temporary folder that
is deleted on success and on failure.

For testing, `UT_TODO_UPDATE_API` points the check at another release record,
`ULTRAPLAN_RELEASE_BASE` points the install at other release assets, and
`ULTRAPLAN_CACHE_DIR` moves the state folder.
