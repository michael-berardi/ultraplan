# UltraPlan guide

The details behind the [README](../README.md).

## Install

macOS (Apple Silicon) and Linux (arm64, x86_64):

```sh
curl -fsSL https://github.com/michael-berardi/ultraplan/releases/latest/download/install.sh | sh
```

The installer checks the download's SHA-256 before it installs anything.
To inspect before running, download the script and read it first.
There is no native Windows build; use WSL.

### Updates

Run `ut-todo update`, or the install command again. In a terminal `ut-todo`
says when a newer release exists; automatic updates stay off unless you run
`ut-todo update --auto on` (see [updates.md](updates.md)).

### From source

With [Clack](https://github.com/michael-berardi/clack) 0.10.10:

```sh
git clone https://github.com/michael-berardi/ultraplan.git
cd ultraplan/clack
clack verify --strict .
clack build --release --strict .
install -m 0755 .clack-out/ut-todo ~/.local/bin/ut-todo
```

### Uninstalling

Delete `~/.ultraplan`, the wrapper `~/.local/bin/ut-todo` and the
[update cache folder](updates.md#privacy-and-files). The installer does not edit
shell profiles, and it leaves a `ut-todo` it did not write alone. See
[the installer](../scripts/install.sh) for location overrides.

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
  see [the core](../clack/src/core.cl) for the operations, including phase selectors.
- Use `--session NAME` or `UT_TODO_SESSION` for a separate named plan.
  `ut-todo --help` lists command syntax; `ut-todo --version` prints the installed version.

Edits, tool calls and tests never mark tasks done. Record changes explicitly,
then reconcile unfinished and blocked tasks before reporting completion.

## Agent integrations

Planning tools stay **lazy by default** (zero upfront tool-schema or prompt
tokens on simple single-step turns; full functionality once activated):

- **Gauss, Steak Pi, and Steak DSH:** built-in lazy tool loaders
  (`load_tools` / `more_tools`) keep planning tools unloaded until requested or
  needed, with zero upfront token cost (including mid-turn dynamic MCP
  `tools/list_changed` refresh on ACP hosts).
- **Claude Code:** load `integrations/claude-code/` with `claude --plugin-dir`.
  The plugin supplies a lazy-loaded planning skill; put `ut-todo` on PATH.
- **Codex, Gemini CLI, OpenCode, Cursor:** copy the
  [AGENTS.md snippet](../integrations/agents-md.md) into your project and put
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

## Development

```sh
(cd clack && clack verify --strict . && clack test . && clack build --release --strict .)
sh scripts/test-cli.sh
```

See [CONTRIBUTING.md](../CONTRIBUTING.md), [SECURITY.md](../SECURITY.md),
[PRIVACY.md](../PRIVACY.md), [CHANGELOG.md](../CHANGELOG.md), and the
[MIT license](../LICENSE).

**Works well with** [Steak Pi](https://github.com/michael-berardi/steak-pi) (subagents & plans) · [USAP](https://github.com/michael-berardi/ultraterm-subagent-protocol) (subagent delegation) · [Gauss](https://github.com/michael-berardi/gauss) (minimal harness) · [All projects →](https://paretocybernetics.com/projects/)

Part of [Pareto Cybernetics](https://paretocybernetics.com/projects/ultraplan/): free, private, open-source tools for working with AI agents.
