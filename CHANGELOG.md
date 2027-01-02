# Changelog

All notable changes to UltraPlan are documented here. The project uses
[Semantic Versioning](https://semver.org/).

## 1.1.5 - 2027-01-02

- The native `ut-todo` is rebuilt and verified on Clack 0.12.0. The commands and their output are the same.

## 1.1.4 - 2026-12-29

- The native `ut-todo` is rebuilt and verified on Clack 0.10.12. The commands and their output are the same.

## 1.1.3 - 2026-12-29

- The native `ut-todo` is rebuilt and verified on Clack 0.10.11. The commands and their output are the same.

## 1.1.2 - 2026-12-28

- The native `ut-todo` is rebuilt and verified on Clack 0.10.10. The commands and their output are the same.

## 1.1.1 - 2026-12-28

- The native `ut-todo` is rebuilt on Clack 0.10.7. The commands and their output are the same.
- Linux release builds and compatibility checks use Linack on macOS when installed, with Docker as fallback.

## 1.1.0 - 2026-12-26

- UltraPlan is now only the native Clack program. The Node.js CLI, the npm package, the Pi extension and the Windows PowerShell installer are removed. On Windows use WSL.
- Linux (arm64, x86_64) gets a native static build; macOS needs Apple silicon.
- `ut-todo update` (with `--check`, `--skip`, `--auto`, `--rollback`) and the daily release notice are built into the native program.
- Running the install command over an older Node.js install replaces it and removes its downloaded Node.js.

## 1.0.8 - 2026-12-25

- The native `ut-todo` is rebuilt on Clack 0.10.0. The commands and their output are the same.

## 1.0.7 - 2026-12-25

- The native `ut-todo` is rebuilt on Clack 0.9.0. The commands and their output are the same.

## 1.0.6 - 2026-12-23

- The native `ut-todo` is rebuilt on Clack 0.6.0. The commands and their output are the same.

## 1.0.5 - 2026-12-22

- The native `ut-todo` is rebuilt on Clack 0.5.3. The commands and their output are the same.
- Development packages are updated (vite, cross-spawn, minimatch).

## 1.0.4 - 2026-12-21

- **The install command works again**: the releases 1.0.2 and 1.0.3 were published without `install.sh`, so the command in the README answered 404. `scripts/build-release.sh` now installs from the finished release folder before it can be published.
- **macOS 14 and later**: the native `ut-todo` was built for macOS 27 only and is now built for macOS 14, signed with a Developer ID, and holds no path of the build machine.
- Linux, Windows and Intel Macs get the Node.js bundle again.

## 1.0.1

- **Lock ownership & input hardening (Clack audit follow-up)**: `ut_unlock` now verifies owner PID before unlinking `.lock`, relative `--cwd` paths are canonicalized to match absolute namespace hashes, and JSON `append` strictly validates all-or-nothing non-empty string items.

## 1.0.0

- **Native Clack `ut-todo` CLI (`clack/`)**: zero-dependency 161 KiB native binary compiled with Clack 0.4.1 (`clack verify --strict`: 22 proved / 0 unproved contracts), delivering ~29.5× faster execution (2.81 ms vs 82.84 ms median per disk-persisted command) and ~34.7× lower peak RSS (2.09 MiB vs 72.67 MiB) compared to the Node.js CLI.
- **Byte-for-byte store & CLI parity**: identical SHA-256 namespace hashing, `todo.json` / `TODO.md` persistence, owner-only `0700`/`0600` permissions, exclusive lockfile with 30s stale-lock recovery, fail-closed Claude session binding, and full interoperability with the Node.js CLI and Pi extension.
- **Release artifact**: `scripts/build-release.sh` now builds and checksums the signed native `ut-todo-darwin-arm64` binary alongside `ultraplan.tar.gz` and the installers.

## 0.7.1 — 2026-12-14

Pinned TUI panel parity and interactive click-to-expand/collapse support.

- **Click-to-expand / click-to-collapse pinned panel (`src/render.ts`, `pi/extension.ts`):** added `expanded`, `clickToToggle`, `onToggle`, and `handleMouse` left-click toggling to `createTodoPanel` and wired `expandedState` across Pi tool updates and session lifecycle transitions.
- **Narrow wrapping & phase-selection hardening (`src/render.ts`):** enforced `MIN_WRAP_WIDTH = 8` and per-line width clamping on wrapped task rows, skipped trailing empty phases in `activePhaseIndex`, and ensured narrow headers never truncate the click hint mid-word.
- Bumped package, lockfile, Claude Code plugin metadata, and README pinned npm example to `0.7.1`.

## 0.7.0 — 2026-12-14

Pi runtime hardening for lazy-by-default activation (caught in real `AgentSession` end-to-end testing).

- **Session-switch zero-cost reset (`pi/extension.ts`):** when `session_start`
  switches to a fresh planless session (such as `/new`), `todo` is deactivated
  again if it was lazily activated by the extension in an earlier session,
  preserving zero upfront cost across sessions without clobbering explicit user
  or host activation (`--tools todo`).
- **`selectedTools` sync (`pi/extension.ts`):** `before_agent_start` now also
  appends `"todo"` to `event.systemPromptOptions.selectedTools` when activating
  lazily, keeping active tool schemas and system-prompt tool lists consistent
  even when co-existing Pi extensions edit `selectedTools`.
- **Broader intent matching & real Pi E2E coverage:** expanded
  `shouldActivateTodoForPrompt` for natural planning phrasing (`write`/`draft`/
  `build`/`outline` a plan, `task list`, `break ... into phases`, `track ...`)
  with zero false positives on simple coding prompts, and added a real
  `@earendil-works/pi-coding-agent` `createAgentSession` end-to-end test in
  `test/extension.test.ts`.
- Bumped package, lockfile, Claude Code plugin metadata, and README pinned npm
  example to `0.7.0`.

## 0.6.0 — 2026-12-14

Lazy-by-default zero-cost planning and collapsible pinned panel support.

- **Pi extension (`pi/extension.ts`):** `createPlanExtension` now registers the
  `todo` tool with `defaultActive: false` by default so trivial turns pay zero
  tool-schema or prompt overhead. The tool activates automatically on
  `session_start` when a saved plan exists, on `before_agent_start` when an
  unfinished plan exists or the user prompt asks for planning or task tracking
  (`shouldActivateTodoForPrompt`), or whenever the host activates it via
  `setActiveTools` / `load_tools`. Pass `lazy: false` in `PlanExtensionDeps` or
  set `ULTRAPLAN_LAZY_TODO=0` to restore eager startup activation.
- **Collapsible pinned panel (`src/render.ts`):** `TodoPanelOptions` now
  supports `collapsed?: boolean` to render a single-line compact summary header
  (overall progress, blocked count, and active task) framed to viewport width.
- **Integrations & docs:** documented lazy-by-default zero-cost loading across
  Pi, Gauss, Steak Pi, Steak DSH, Claude Code, and `AGENTS.md` hosts; updated
  the Claude Code skill and `AGENTS.md` snippet to skip tracking on trivial
  one-step edits.
- Bumped package, lockfile, Claude Code plugin metadata, and README pinned npm
  example to `0.6.0`.

## 0.5.4 — 2026-11-27

Privacy and local-data release on top of 0.5.2 (0.5.3 was never released).

- Added `PRIVACY.md`: everything UltraPlan sends and writes. It covers the
  anonymous daily update check and its opt-outs (`UT_TODO_NO_UPDATE_CHECK=1`,
  `ut-todo update --auto-check off`), every local path with its contents,
  lifetime and what removes it, and how to delete everything. The README
  Privacy section is now a five-line summary that links to it. `docs/updates.md`,
  `SECURITY.md`, the AGENTS.md snippet and the Claude Code skill describe the
  same check. The package now ships `PRIVACY.md` and `docs/`.
- Local-data cleanup: after a successful plan command, `ut-todo` removes debris
  older than its lifetime: crash staging in the plan folder and the update
  cache (1 hour), a stale plan lock (30 s), an expired check claim (14 s), a
  dead update's install lock (10 minutes), an `update.log` 7 days after its
  last line, installer and wrapper staging (1 hour), and only its own
  `ut-todo-update-*`, `ultraplan-install.*` and `ultraplan-install-*` temp
  folders (1 day). Plans, `update.json`, live releases and Node.js runtimes are
  never touched. `ULTRAPLAN_NO_LOCAL_CLEANUP=1` skips the pass.
- The same pass is a backstop for the rollback copy: it removes
  `<app>/release-<new>.previous` once the release the wrapper names has run a
  command, or 7 days after the swap, even if `update.json` and its rollback
  record were deleted. `ut-todo update --rollback` is unchanged.
- The Claude Code skill now tells agents to run `ut-todo update` only when the
  operator asks, because outside a terminal it installs without a prompt.
- The package, lockfile and Claude Code plugin metadata are at 0.5.4, and the
  README's npm example pins `v0.5.4`.

## 0.5.2 — 2026-11-26

- `ut-todo --version` and `ut-todo version` print `ut-todo <version>` (read
  from the installed `package.json`) and exit 0. Before, both failed with
  `unknown op`. `ut-todo --help` and the README list them.
- Commands started at the same time now share one daily update check instead
  of each sending a request. The first one marks the check in flight with a
  0600 `update.claim` file in the update cache folder; the others use the
  cached result. The file is removed when the check ends, also when the
  command fails, and a claim left by a process that died is replaced after
  14 seconds.

## 0.5.1 — 2026-11-26

- Privacy: the CLI and Pi extension now create the plan store with 0700
  directories and 0600 files, and tighten stores written by older versions.
- Both installers set `DO_NOT_TRACK=1` for the processes they start (and
  restore the caller's value on Windows). The test runner does the same.
- A privacy test runs the CLI with every network API blocked, checks the store's
  file modes, fails if telemetry code or endpoints are added, and allows network
  code only in the update module, which may reach only GitHub.
- README: a short Privacy section; the detail (what is stored, for how long,
  what goes over the network) is in `PRIVACY.md`.
- Update notices. On a terminal, `ut-todo` checks once a day for a newer
  release (one anonymous request to the public GitHub release record) and
  prints a two-line notice on stderr after your command. It stays silent in
  `json` output, pipes, CI and agent shells, and with
  `UT_TODO_NO_UPDATE_CHECK=1` or `ut-todo update --auto-check off`.
- `ut-todo update` installs the new release. Installer installs download the
  release's installer, check it against `SHA256SUMS` and run it; the installer
  checks the archive and keeps the replaced release for `ut-todo update
  --rollback` until the new one has run once (7 days at most). npm global
  installs run npm; source checkouts get the `git pull` command.
- `ut-todo update --check` (exit 0, 10 or 1), `--skip` and `--auto on|off|status`.
  Automatic updates are off by default. Update state is one 0600 file in the
  platform cache folder, plus a log under 256 KB only after an automatic
  install; see `docs/updates.md` and `PRIVACY.md`.
- Installers: `ULTRAPLAN_KEEP_PREVIOUS` (set by `ut-todo update`) keeps the
  replaced release as the single rollback copy.

## 0.4.2 — 2026-11-12

- Windows installer fix: adding the bin folder to your user Path no longer
  turns entries such as `%USERPROFILE%\AppData\Local\Microsoft\WindowsApps`
  into fixed, expanded text, and keeps the Path value expandable. The folder is
  recognised as already present whether it is listed literally or through a
  variable. The installer's helper functions now live inside one function, so
  `irm | iex` leaves nothing in your session. Linux and macOS: the fallback
  health check works when your home folder path contains a space.

## 0.4.1 — 2026-11-11

- Installer fixes (no change to `ut-todo` itself). Windows: the `ut-todo.cmd`
  shim no longer breaks when your user name has non-ASCII letters (it uses
  paths relative to the shim, or the console code page for a custom bin
  folder); the release is unpacked inside UltraPlan's own folder, so installs
  work when `%TEMP%` is on another drive; stderr output from Node no longer
  aborts the install on Windows PowerShell 5.1; a relative or slash-style
  `ULTRAPLAN_HOME` no longer deletes the release just installed; the script
  runs inside a function so `irm | iex` leaves no variables or error
  preference in your session. macOS, Linux and Windows: the installer never
  overwrites an existing `ut-todo` it did not write (it says so and leaves it),
  and the wrapper pins the absolute path of the Node it verified.

## 0.4.0 — 2026-11-11

- One-step installers. `scripts/install.sh` (macOS and Linux) and
  `scripts/install.ps1` (Windows) download the release archive, verify its
  SHA-256, install under `~/.ultraplan` (Windows `%LOCALAPPDATA%\UltraPlan`)
  and put `ut-todo` on your PATH. They use the Node 22.19+ already on the
  machine or fetch the official Node into the tool's own folder, checksum
  verified. Re-running upgrades in place; no sudo, no shell profile edits.
  `scripts/build-release.sh` builds the release assets (archive, installers,
  SHA256SUMS) deterministically, and `scripts/test-install.sh` tests the
  installers on macOS, in an Ubuntu container and under PowerShell 7.

## 0.3.0 — 2026-11-01

- Shipped files name no person. Badges and install commands use a
  `your-github-username` placeholder (replace it with this repository's GitHub
  owner), SECURITY.md and CONTRIBUTING.md point at this repository's own
  Security tab and issues, and the Claude Code plugin manifest credits the
  copyright holder. The LICENSE and package.json's author and registry fields
  are legal metadata and are unchanged.
- `test/neutrality.test.ts` fails the suite when a shipped file names a person
  or a concrete model id or provider route. The `ut-todo` command, its
  `.steak-pi/todo/` store and its file format are unchanged.

## 0.2.0 — 2026-10-16

- Renamed from UltraTerm Plan to UltraPlan. The repository is now
  `your-github-username/ultraplan` (old links redirect), and the npm package
  and Claude Code plugin are named `ultraplan`. The `ut-todo` command, its
  store and its file format are unchanged. Install with
  `npm install --global github:your-github-username/ultraplan#v0.2.0`.

## 0.1.2 — 2026-09-26

- `ut-todo` now works when installed under `node_modules`, including
  `npm install --global github:your-github-username/ultraplan#v0.1.2`. Node
  refuses to strip TypeScript types inside `node_modules`, so the CLI strips
  its dependency-free core explicitly in that case. A regression test covers it.

## 0.1.1 — 2026-09-26

Tag only. Its README advertised a global install that failed with
`ERR_UNSUPPORTED_NODE_MODULES_TYPE_STRIPPING`; use 0.1.2.

- Package metadata points at this repository; the published file set now
  includes the README and license.
- A fresh clone can run the checks: development dependencies and a lockfile
  are declared, so `npm install && npm run typecheck && npm test` works.
- Added CONTRIBUTING.md, SECURITY.md and a `.gitignore`.

## 0.1.0 — 2026-09-24

Initial packaged release, extracted unchanged from Steak Pi's todo feature:

- `src/core.ts` — the pure phased task state machine (moved from Steak Pi's
  `src/todo-core.ts`): ordered phases, single active task with auto-promotion,
  atomic bulk transitions, idempotent re-init that preserves recorded progress,
  honest blocked states. No imports, no I/O.
- `src/render.ts` — the native Pi pinned-panel renderer (moved from Steak Pi's
  `src/todo-render.ts`).
- `pi/extension.ts` — the Pi tool, persistence, maintenance guidance and pinned
  panel (moved from Steak Pi's `extensions/todo.ts`), with Steak Pi's own
  pinned-panel compositor and session-file canonicalizer injected as deps.
- `bin/ut-todo` — a shell CLI for any agent: `init/start/done/drop/block/
  unblock/rm/append/view/json`, byte-identical output to the Pi tool, same
  `.steak-pi/todo/<hash>` store.
- `integrations/` — a minimal Claude Code plugin (plugin.json, skill, bin
  link) and a copy-paste `AGENTS.md` snippet for Codex, Gemini CLI, OpenCode,
  Cursor and any other AGENTS.md-reading agent.
