# UltraPlan

UltraPlan keeps your coding agent's to-do list in a file you can read, so you always know what is done, what is next and what is stuck.

[Website](https://paretocybernetics.com/projects/ultraplan/) · [Guide](docs/guide.md) · [Releases](https://github.com/michael-berardi/ultraplan/releases) · [Changelog](CHANGELOG.md)

Agents lose track during long jobs, or say they are finished when they are not. UltraPlan keeps the plan outside the conversation. A task is only done when the agent records it, and a blocked task can say why.

```text
1. Inspect (2/2)
   [x] read code
   [x] map callers
2. Build (1/2)
   [x] edit
   [!] test — test server is down
Overall: 3/4 done.
```

## Install

On macOS and Linux:

```sh
curl -fsSL https://github.com/michael-berardi/ultraplan/releases/latest/download/install.sh | sh
```

On Windows, in PowerShell:

```powershell
irm https://github.com/michael-berardi/ultraplan/releases/latest/download/install.ps1 | iex
```

A Mac with Apple silicon needs macOS 14 or newer and nothing else. Other computers need Node.js 22.19 or newer, and the installer can usually add it. There are [other ways to install and remove it](docs/guide.md#install).

## First use

Try it in an empty folder, because a new plan replaces the one that is there. Make a plan and record some progress:

```sh
ut-todo init 'Inspect:read code,map callers' 'Build:edit,test'
ut-todo done read
ut-todo done 'map callers' edit
ut-todo block test --reason 'test server is down'
ut-todo view
```

You can shorten a task name, as with "read" above, if only one task begins that way.

## Use it with your agent

- **Claude Code:** start it with `claude --plugin-dir integrations/claude-code` from a copy of this repository.
- **Codex, Gemini CLI, OpenCode and Cursor:** add [these instructions](integrations/agents-md.md) to your project.
- **Pi:** use [the extension](pi/extension.ts), which also shows the plan on screen.
- **Gauss, Steak Pi and Steak DSH:** nothing to do. Planning is built in.

Any other agent that can run a command can use it too.

## Good to know

- One task is active at a time, unless you start several on purpose.
- Editing files or passing tests never marks a task as done.
- Each project has its own plan. Give a plan a name if two agents need separate ones.

## Privacy

- No telemetry, accounts or model calls. Your plans stay in your project, in the folder `.steak-pi/todo`.
- On Apple silicon it never goes online; run the install line again to update.
- The Node.js version makes one anonymous update check a day in a terminal. Set `UT_TODO_NO_UPDATE_CHECK=1` to turn it off.
- [PRIVACY.md](PRIVACY.md) lists every file and how to delete it.

## Development

See [Contributing](CONTRIBUTING.md) and [Security](SECURITY.md).

## License

[MIT](LICENSE). UltraPlan is part of [Pareto Cybernetics](https://paretocybernetics.com/projects/ultraplan/).
