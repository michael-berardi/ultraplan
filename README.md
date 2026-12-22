# UltraPlan

[![Latest release](https://img.shields.io/github/v/release/michael-berardi/ultraplan?style=flat-square&label=release)](https://github.com/michael-berardi/ultraplan/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-green?style=flat-square)](LICENSE)
[![Clack: 0.4.1](https://img.shields.io/badge/clack-0.4.1-2b6cb0?style=flat-square)](clack/clack.toml)
[![Node: 22.19+](https://img.shields.io/badge/node-22.19%2B-339933?style=flat-square&logo=node.js&logoColor=white)](package.json)
[![Dependencies](https://img.shields.io/badge/dependencies-0-555?style=flat-square)](package.json)

**Your coding agent's plan, in local files you can read — one active task, honest blocked states.**

[Install](#install) · [First plan](#first-plan) · [Commands and rules](#commands-and-rules) · [Agent integrations](#agent-integrations) · [Privacy](#privacy)

Phased task tracking for coding agents and people reviewing their work.
`ut-todo` keeps progress in local JSON and Markdown, outside the agent's
context window. Tasks advance only when you record a change.

The native `ut-todo` CLI is built in Clack (`clack/`) as a 161 KiB zero-dependency binary with 22 statically proved state-machine contracts — running ~29.5× faster (2.8 ms vs 82.8 ms per command) at ~34.7× lower peak memory (2.1 MiB vs 72.7 MiB RSS) than the Node.js implementation while sharing the exact same on-disk store byte-for-byte. The Node.js CLI (`bin/ut-todo`) and optional Pi UI extension (`pi/extension.ts`) remain available for Node 22.19+ environments.

## Install

macOS / Linux:

```sh
curl -fsSL https://github.com/michael-berardi/ultraplan/releases/latest/download/install.sh | sh
```

Windows (PowerShell 5.1 or 7):

```powershell
irm https://github.com/michael-berardi/ultraplan/releases/latest/download/install.ps1 | iex
```

The installers check every download's SHA-256. On a Mac with Apple silicon you get
the native binary, which needs no Node.js. Elsewhere they use an existing
Node.js 22.19+ or download Node into the tool's folder.
To inspect before running, download the script and read it first.

With Node.js 22.19+ already installed, you can instead use npm:

```sh
npm install --global github:michael-berardi/ultraplan#v1.0.4
```

### Updates

Run the install command again. The Node.js CLI also checks once a day on a terminal
for a newer release and says so after your command: `ut-todo update` installs it,
verified, and automatic updates stay off unless you run `ut-todo update --auto on`
(see [docs/updates.md](docs/updates.md)). The native binary has no `update` command.

### Native Clack binary

Download the prebuilt Apple Silicon binary from [Releases](https://github.com/michael-berardi/ultraplan/releases/latest) (`ut-todo-darwin-arm64`), or build from source with Clack:

```sh
git clone https://github.com/michael-berardi/ultraplan.git
cd ultraplan/clack
clack verify --strict .
clack build --release --strict .
install -m 0755 .clack-out/ut-todo ~/.local/bin/ut-todo
ut-todo --version
```

### From source (Node.js)

```sh
git clone https://github.com/michael-berardi/ultraplan.git
cd ultraplan
npm install --global .
ut-todo --help
```

Use an npm prefix you can write to. npm links this directory, so keep it
in place while installed. To try it without installing, run
`node bin/ut-todo --help` from the repository directory.

### Uninstalling

The shell installer creates a command wrapper in the user's local bin
folder. If that folder is not on PATH, follow the printed instruction;
it does not edit shell profiles. The Windows installer adds its bin folder
to the user Path; open a new shell afterward. Existing commands not owned
by the installer are left alone. Running the installer again also updates.

To uninstall, delete the tool's install folder, its command wrapper and its
[update cache folder](docs/updates.md#privacy-and-files); on Windows also remove
the bin folder from the user Path. For npm installs, use `npm uninstall --global ultraplan`.
See [the shell installer](scripts/install.sh) and
[PowerShell installer](scripts/install.ps1) for install-location overrides.

## First plan

Run these commands from your project directory:

```sh
ut-todo init 'Inspect:read code,map callers' 'Build:edit,test'
ut-todo done read
ut-todo block test --reason 'flaky upstream'
ut-todo json '{"op":"done","items":["map callers","edit"]}'
ut-todo view
```

The final checklist is:

```text
1. Inspect (2/2)
   [x] read code
   [x] map callers
2. Build (1/2)
   [x] edit
   [!] test — flaky upstream
Overall: 3/4 done.
```

If UltraPlan kept your agent's work legible across long runs, starring the repo helps other developers find it. Rough edges → [open an issue](https://github.com/michael-berardi/ultraplan/issues).

## Commands and rules

- `init 'Phase:task,task' ...` creates an ordered plan. Repeating the identical
  list preserves progress; a different list replaces it and resets progress.
- `start TASK` makes one task active. `start TASK TASK ...` deliberately keeps
  multiple tasks active. When none is active, the earliest pending task is
  promoted, skipping blocked tasks. Phase ordering is not an execution barrier.
- `done TASK`, `block TASK --reason TEXT`, and `unblock TASK` record transitions.
  Exact task names or unique prefixes work. Blocked tasks never auto-promote.
- `append PHASE TASK ...` adds tasks. `drop TASK` and `rm TASK` remove tasks.
- Bulk transitions apply all or nothing: an invalid target leaves state unchanged.
- `view` prints the checklist. `json '{"op":"view"}'` accepts native operations;
  see [the core API](src/core.ts) for the operation types, including phase selectors.
- Use `--session NAME` or `UT_TODO_SESSION` for a separate named plan.
  `ut-todo --help` lists command syntax; `ut-todo --version` prints the installed version.

Edits, tool calls and tests never mark tasks done. Record changes explicitly,
then reconcile unfinished and blocked tasks before reporting completion.

## Agent integrations

Planning tools stay **lazy by default** (zero upfront tool-schema or prompt
tokens on simple single-step turns; full functionality once activated):

- **Pi:** [the extension](pi/extension.ts) provides the native `todo` tool and
  collapsible pinned panel (`src/render.ts`). It registers `todo` with
  `defaultActive: false` and activates it automatically when a session already
  has a plan, when the user prompt asks for planning or task tracking, or when
  the host activates it via `setActiveTools` / `load_tools` (pass
  `lazy: false` or set `ULTRAPLAN_LAZY_TODO=0` to activate eagerly). Its state
  machine, renderer and extension were extracted from the original host; the
  shared store format is retained for compatibility.
- **Gauss, Steak Pi, and Steak DSH:** built-in lazy tool loaders
  (`load_tools` / `more_tools`) keep planning tools unloaded until requested or
  needed, with zero upfront token cost (including mid-turn dynamic MCP
  `tools/list_changed` refresh on ACP hosts).
- **Claude Code:** load `integrations/claude-code/` with `claude --plugin-dir`.
  The plugin supplies a lazy-loaded planning skill and a CLI wrapper.
- **Codex, Gemini CLI, OpenCode, Cursor:** copy the
  [AGENTS.md snippet](integrations/agents-md.md) into your project and put
  `ut-todo` on PATH.
- Other agents can use the CLI through a shell.

## Storage

```text
<project>/.steak-pi/todo/<sha256(JSON.stringify([sessionFile, sessionId]))>/
├── todo.json
└── TODO.md
```

JSON contains phases and items with `content`, `status`, and optional `reason`.
Statuses are `pending`, `in_progress`, `done`, and `blocked`. Markdown is the
readable checklist and is written before JSON.

Explicit session names take precedence. Otherwise the CLI uses Claude Code's
session when its ID and unique transcript are available, or a stable per-directory
plan. An indicated Claude session with no unique transcript fails rather than
silently selecting another plan. Separate agents share a list only when they
resolve to the same project and owner. Stored files survive context compaction.

## Privacy

- Network: one anonymous update check a day on a terminal; turn it off with `UT_TODO_NO_UPDATE_CHECK=1` or `ut-todo update --auto-check off`.
- Updates install only when you run `ut-todo update`, or automatically if you opt in with `ut-todo update --auto on`.
- No telemetry, analytics, accounts or identifiers, and no model API calls from UltraPlan.
- Plans stay in `<project>/.steak-pi/todo/` as plain files, owner-only on macOS and Linux; stale temporary files are cleaned up automatically.
- Every file UltraPlan writes, how long it lives and how to delete it: [PRIVACY.md](PRIVACY.md).

## Development

```sh
npm install
npm run typecheck
npm test
```

See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md),
[PRIVACY.md](PRIVACY.md), [CHANGELOG.md](CHANGELOG.md), and the
[MIT license](LICENSE).

---

**Works well with** [Steak Pi](https://github.com/michael-berardi/steak-pi) (Pi subagents & plans) · [USAP](https://github.com/michael-berardi/ultraterm-subagent-protocol) (subagent delegation) · [Gauss](https://github.com/michael-berardi/gauss) (minimal harness) · [All projects →](https://paretocybernetics.com/projects/)

Part of [Pareto Cybernetics](https://paretocybernetics.com/projects/ultraplan/): free, private, open-source tools for working with AI agents.
