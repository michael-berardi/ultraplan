# UltraPlan

Your coding agent’s plan survives context compaction. See what’s done, what’s next and what’s blocked in one readable file.

**A task is done only when that is recorded. Editing files or passing tests never marks it done.**

[Website](https://paretocybernetics.com/projects/ultraplan/) · [Guide](docs/guide.md) · [Releases](https://github.com/michael-berardi/ultraplan/releases) · [Changelog](CHANGELOG.md)

```text
1. Inspect (2/2)
   [x] read code
   [x] map callers
2. Build (1/2)
   [x] edit
   [!] test — test server is down
Overall: 3/4 done.
```

## Why UltraPlan

- **A record you can check.** A task is done only when the agent records it, not when it says it is finished.
- **Blocked work says why.** A blocked task carries its reason and is never picked up again by itself.
- **All or nothing.** A bulk change with one bad task name leaves the plan untouched.
- **One small native program.** No Node, Python or other runtime.

## Install

On macOS (Apple silicon, macOS 14 or newer) and Linux (arm64 or x86_64):

```sh
curl -fsSL https://github.com/michael-berardi/ultraplan/releases/latest/download/install.sh | sh
```

The installer checks the download's SHA-256 first. [Other ways to install and remove it](docs/guide.md#install).

## First use

Try it in an empty folder, because a new plan replaces the one that is there:

```sh
ut-todo init 'Inspect:read code,map callers' 'Build:edit,test'
ut-todo done read
ut-todo done 'map callers' edit
ut-todo block test --reason 'test server is down'
ut-todo view
```

You see the checklist above. A task name can be shortened, as with "read", if only one task begins that way.

## Use it with your agent

- **Claude Code:** put `ut-todo` on your PATH, then run `claude --plugin-dir integrations/claude-code` from a copy of this repository.
- **Codex, Gemini CLI, OpenCode and Cursor:** add [these instructions](integrations/agents-md.md) to your project.
- **Gauss, Steak Pi and Steak DSH:** planning is built in.
- **Anything else:** if it can run a shell command, it can use UltraPlan.

## What you can do

- Group tasks into ordered phases and add or drop tasks as the work changes.
- Keep separate named plans when two agents work in one project.
- Update with a verified download and roll back with one command. See [Updates](docs/updates.md).

## Limits

- macOS on Apple silicon and Linux; on Windows, use WSL.
- One task is active at a time, unless you start several on purpose.
- UltraPlan records what the agent reports. It does not test the work itself.

## Privacy

- No telemetry, accounts or model calls. Plans stay in your project, in the folder `.steak-pi/todo`.
- In a terminal it makes one anonymous update check a day. Set `UT_TODO_NO_UPDATE_CHECK=1` to turn it off.
- [PRIVACY.md](PRIVACY.md) lists every file and how to delete it.

## License

[MIT](LICENSE). See [Contributing](CONTRIBUTING.md) and [Security](SECURITY.md). UltraPlan is part of [Pareto Cybernetics](https://paretocybernetics.com/projects/ultraplan/).
