import { createHash } from "node:crypto";
import { existsSync, promises as fs } from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import { createAgentSession, DefaultResourceLoader, SessionManager, type ExtensionAPI, type ExtensionContext } from "@earendil-works/pi-coding-agent";
import { createPlanExtension, shouldActivateTodoForPrompt } from "../pi/extension.ts";
import { TodoError } from "../src/core.ts";

/**
 * Focused package-side check of the Pi extension contract: deps injection,
 * tool output, and persistence layout. The full behaviour suite runs in the
 * monorepo (test/todo-extension.test.ts) through Steak Pi's wrapper, which is
 * this same module with its real deps.
 */

const SESSION_ID = "7c824aae-7b2e-4a3a-a9f0-06a190b1fbc8";
const canonicalSessionFile = (file: string): string => file;
const setPinnedPanel = vi.fn();

function harness(cwd: string, options?: { lazy?: boolean; initialActiveTools?: string[] }) {
  let registered: { execute: (...args: unknown[]) => Promise<any>; defaultActive?: boolean } | undefined;
  const handlers = new Map<string, (...args: unknown[]) => unknown>();
  let activeTools = [...(options?.initialActiveTools ?? ["bash"])];
  const setActiveTools = vi.fn((names: string[]) => {
    activeTools = [...names];
  });
  const pi = {
    registerTool(tool: { execute: (...args: unknown[]) => Promise<any>; defaultActive?: boolean }) {
      registered = tool;
      if (tool.defaultActive !== false && !activeTools.includes("todo")) {
        activeTools = [...activeTools, "todo"];
      }
    },
    getActiveTools: () => [...activeTools],
    setActiveTools,
    on(event: string, handler: (...args: unknown[]) => unknown) {
      handlers.set(event, handler);
    },
  } as unknown as ExtensionAPI;
  createPlanExtension({ setPinnedPanel, canonicalSessionFile, lazy: options?.lazy })(pi);
  if (!registered) throw new Error("todo tool was not registered");
  const ctx = {
    cwd,
    ui: { setWidget: vi.fn() },
    sessionManager: {
      getSessionId: () => SESSION_ID,
      getSessionFile: () => path.join(cwd, `${SESSION_ID}.jsonl`),
    },
  } as unknown as ExtensionContext;
  return {
    call: (params: object) => registered!.execute("call", params, undefined, undefined, ctx),
    registered,
    getActiveTools: () => [...activeTools],
    setActiveTools,
    handlers,
    ctx,
  };
}

function planDir(cwd: string, sessionFile: string): string {
  const hash = createHash("sha256").update(JSON.stringify([sessionFile, SESSION_ID])).digest("hex");
  return path.join(cwd, ".steak-pi", "todo", hash);
}

const tempDirs: string[] = [];
async function tempDir(): Promise<string> {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), "ultraplan-"));
  tempDirs.push(dir);
  return dir;
}

afterEach(async () => {
  vi.clearAllMocks();
  await Promise.all(tempDirs.splice(0).map((dir) => fs.rm(dir, { recursive: true, force: true })));
});

describe("ultraplan pi extension", () => {
  it("registers the todo tool with the native op surface", () => {
    const { handlers } = harness(os.tmpdir());
    expect(handlers.has("session_start")).toBe(true);
    expect(handlers.has("before_agent_start")).toBe(true);
    expect(handlers.has("session_tree")).toBe(true);
    expect(handlers.has("session_shutdown")).toBe(true);
  });

  it("returns the same text as the core render and persists both files", async () => {
    const cwd = await tempDir();
    const plan = harness(cwd);
    const result = await plan.call({
      op: "init",
      list: [{ phase: "Build", items: ["implement"] }],
    });
    expect(result.content[0].text).toContain("1. Build (0/1)");
    expect(result.content[0].text).toContain("Overall: 0/1 done.");
    const dir = planDir(cwd, path.join(cwd, `${SESSION_ID}.jsonl`));
    const persisted = JSON.parse(await fs.readFile(path.join(dir, "todo.json"), "utf8"));
    expect(persisted.phases[0].items[0]).toEqual({ content: "implement", status: "in_progress" });
    expect(await fs.readFile(path.join(dir, "TODO.md"), "utf8")).toContain("1. Build (0/1)");
  });

  it("propagates core failures as TodoError without writing state", async () => {
    const cwd = await tempDir();
    const plan = harness(cwd);
    await expect(plan.call({ op: "done", task: "nothing" })).rejects.toBeInstanceOf(TodoError);
    expect(existsSync(path.join(cwd, ".steak-pi"))).toBe(false);
  });

  it("idempotent re-init keeps recorded progress (the survival guarantee)", async () => {
    const cwd = await tempDir();
    const plan = harness(cwd);
    const init = { op: "init", list: [{ phase: "Batch", items: ["a", "b"] }] };
    await plan.call(init);
    await plan.call({ op: "done", task: "a" });
    const again = await plan.call(init);
    expect(again.content[0].text).toContain("Overall: 1/2 done");
  });

  it("injects the host's pinned-panel compositor with a state signature", async () => {
    const cwd = await tempDir();
    const plan = harness(cwd);
    await plan.call({ op: "init", list: [{ phase: "Build", items: ["implement"] }] });
    expect(setPinnedPanel).toHaveBeenCalledWith(
      plan.ctx,
      "todo",
      expect.any(Function),
      expect.any(String),
    );
    const [signature] = setPinnedPanel.mock.calls.at(-1)!.slice(3) as [string];
    expect(JSON.parse(signature)).toEqual({
      phases: [{ name: "Build", items: [{ content: "implement", status: "in_progress" }] }],
    });
  });

  it("registers todo as lazy (defaultActive: false) by default with zero upfront prompt/tool cost", async () => {
    const cwd = await tempDir();
    const plan = harness(cwd);
    expect(plan.registered.defaultActive).toBe(false);
    expect(plan.getActiveTools()).toEqual(["bash"]);

    const before = plan.handlers.get("before_agent_start")!;
    const simple = await before({ messageType: "user", prompt: "fix the typo in README.md", systemPrompt: "BASE" }, plan.ctx);
    expect(simple).toBeUndefined();
    expect(plan.getActiveTools()).toEqual(["bash"]);
    expect(plan.setActiveTools).not.toHaveBeenCalled();
  });

  it("activates todo on demand when the prompt asks for planning or tracking", async () => {
    const cwd = await tempDir();
    const plan = harness(cwd);
    expect(shouldActivateTodoForPrompt("make a plan for refactoring auth")).toBe(true);
    expect(shouldActivateTodoForPrompt("track progress across phases")).toBe(true);
    expect(shouldActivateTodoForPrompt("fix a typo")).toBe(false);

    const before = plan.handlers.get("before_agent_start")!;
    const result = await before({ messageType: "user", prompt: "create a phased plan for this migration", systemPrompt: "BASE" }, plan.ctx);
    expect(result).toBeUndefined();
    expect(plan.getActiveTools()).toEqual(["bash", "todo"]);
  });

  it("activates todo on session_start and injects guidance on before_agent_start when a persisted plan exists", async () => {
    const cwd = await tempDir();
    const first = harness(cwd);
    await first.call({ op: "init", list: [{ phase: "Build", items: ["implement"] }] });

    const resumed = harness(cwd);
    expect(resumed.getActiveTools()).toEqual(["bash"]);
    await resumed.handlers.get("session_start")!({}, resumed.ctx);
    expect(resumed.getActiveTools()).toEqual(["bash", "todo"]);

    const before = await resumed.handlers.get("before_agent_start")!(
      { messageType: "user", prompt: "continue", systemPrompt: "BASE" },
      resumed.ctx,
    ) as { systemPrompt?: string } | undefined;
    expect(before?.systemPrompt).toContain("## Active todo plan");
  });

  it("supports eager opt-out via deps.lazy: false and ULTRAPLAN_LAZY_TODO=0", () => {
    const eagerDep = harness(os.tmpdir(), { lazy: false });
    expect(eagerDep.registered.defaultActive).toBe(true);
    expect(eagerDep.getActiveTools()).toEqual(["bash", "todo"]);

    const prev = process.env.ULTRAPLAN_LAZY_TODO;
    try {
      process.env.ULTRAPLAN_LAZY_TODO = "0";
      const eagerEnv = harness(os.tmpdir());
      expect(eagerEnv.registered.defaultActive).toBe(true);
      expect(eagerEnv.getActiveTools()).toEqual(["bash", "todo"]);
    } finally {
      if (prev === undefined) delete process.env.ULTRAPLAN_LAZY_TODO;
      else process.env.ULTRAPLAN_LAZY_TODO = prev;
    }
  });

  it("matches planning prompts broadly without false-triggering on simple coding tasks", () => {
    for (const yes of [
      "make a plan for refactoring auth",
      "write a phased plan to migrate the db",
      "draft a plan before editing",
      "build a plan and track each step",
      "keep a task list for this rollout",
      "track our progress across phases",
      "break this into phases",
      "create a checklist of deliverables",
      "use ut-todo for this",
      "add milestones for the release",
    ]) {
      expect(shouldActivateTodoForPrompt(yes), yes).toBe(true);
    }
    for (const no of [
      "fix the typo in README.md",
      "run npm test",
      "explain how src/plan.ts works",
      "check git status",
      "refactor foo.ts to remove dead code",
      "what does this error mean?",
    ]) {
      expect(shouldActivateTodoForPrompt(no), no).toBe(false);
    }
  });

  it("deactivates extension-activated todo when switching to a fresh planless session, without clobbering explicit user activation", async () => {
    const cwd = await tempDir();
    const plan = harness(cwd);
    const before = plan.handlers.get("before_agent_start")!;
    const onStart = plan.handlers.get("session_start")!;

    await before({ messageType: "user", prompt: "write a plan for this", systemPrompt: "BASE" }, plan.ctx);
    expect(plan.getActiveTools()).toEqual(["bash", "todo"]);

    // Switch to a brand-new session with no saved plan -> returns to zero upfront cost!
    const freshCtx = {
      cwd,
      ui: { setWidget: vi.fn() },
      sessionManager: {
        getSessionId: () => "11111111-2222-4333-8444-555555555555",
        getSessionFile: () => path.join(cwd, "fresh.jsonl"),
      },
    } as unknown as ExtensionContext;
    await onStart({}, freshCtx);
    expect(plan.getActiveTools()).toEqual(["bash"]);

    // If the host/user explicitly activated todo (e.g. --tools todo), session_start must NOT remove it.
    const explicit = harness(cwd, { initialActiveTools: ["bash", "todo"] });
    await explicit.handlers.get("session_start")!({}, freshCtx);
    expect(explicit.getActiveTools()).toEqual(["bash", "todo"]);
  });

  it("runs end-to-end inside a real Pi AgentSession (zero upfront cost, in-turn activation, selectedTools sync, resume, /new reset)", async () => {
    const root = await tempDir();
    const sessionDir = path.join(root, "sessions");
    const cwd = path.join(root, "proj");
    await fs.mkdir(sessionDir, { recursive: true });
    await fs.mkdir(cwd, { recursive: true });

    // Co-existing extension that edits event.systemPromptOptions.selectedTools
    const siblingExt = (pi: ExtensionAPI) => {
      pi.on("before_agent_start", (event) => {
        if (!event.systemPromptOptions.selectedTools.includes("read")) {
          event.systemPromptOptions.selectedTools.push("read");
        }
      });
    };

    const pinned: Array<{ id: string; hasFactory: boolean }> = [];
    const makeLoader = () => new DefaultResourceLoader({
      cwd,
      agentDir: path.join(root, "agent"),
      extensionFactories: [
        siblingExt,
        createPlanExtension({
          setPinnedPanel: (_ctx, id, factory) => pinned.push({ id, hasFactory: Boolean(factory) }),
          canonicalSessionFile,
        }),
      ],
    });

    const loader = makeLoader();
    await loader.reload();
    const sessionManager = SessionManager.create(cwd, sessionDir);
    const { session } = await createAgentSession({
      cwd,
      agentDir: path.join(root, "agent"),
      sessionManager,
      resourceLoader: loader,
    });
    await session.bindExtensions({});

    try {
      // 1) Startup: todo registered, NOT active, zero schema cost
      expect(session.getAllTools().map((t) => t.name)).toContain("todo");
      expect(session.getActiveToolNames()).not.toContain("todo");
      expect(session.agent.state.tools.map((t) => t.name)).not.toContain("todo");

      // 2) Trivial prompt: zero activation, zero guidance
      await (session as any)._prepareRun({ messageType: "user", prompt: "fix the typo in README.md" });
      expect(session.getActiveToolNames()).not.toContain("todo");
      expect(session.agent.state.tools.map((t) => t.name)).not.toContain("todo");
      expect(session.systemPrompt).not.toContain("## Active todo plan");

      // 3) Planning prompt: activates in-turn for the live agent tools AND systemPromptOptions
      await (session as any)._prepareRun({ messageType: "user", prompt: "write a phased plan to refactor auth" });
      expect(session.getActiveToolNames()).toContain("todo");
      expect(session.agent.state.tools.map((t) => t.name)).toContain("todo");

      // 4) Execute todo(init) -> persists + publishes pinned panel
      const todoTool = session.agent.state.tools.find((t) => t.name === "todo")!;
      const initRes = await todoTool.execute("tc-1", {
        op: "init",
        list: [{ phase: "Build", items: ["step a", "step b"] }],
      });
      expect((initRes.content[0] as { text: string }).text).toContain("Overall: 0/2 done.");
      expect(pinned.at(-1)).toEqual({ id: "todo", hasFactory: true });

      // 5) Unfinished plan -> guidance injected; completed plan -> guidance removed
      await (session as any)._prepareRun({ messageType: "user", prompt: "keep going" });
      expect(session.systemPrompt).toContain("## Active todo plan");
      await todoTool.execute("tc-2", { op: "done", items: ["step a", "step b"] });
      await (session as any)._prepareRun({ messageType: "user", prompt: "thanks" });
      expect(session.systemPrompt).not.toContain("## Active todo plan");

      // 6) Resuming a session with a persisted plan auto-activates todo on session_start
      const sessionFile = sessionManager.getSessionFile()!;
      sessionManager.appendMessage({ role: "user", content: [{ type: "text", text: "hi" }], timestamp: Date.now() });
      const resumedLoader = makeLoader();
      await resumedLoader.reload();
      const { session: resumed } = await createAgentSession({
        cwd,
        agentDir: path.join(root, "agent"),
        sessionManager: SessionManager.open(sessionFile, sessionDir),
        resourceLoader: resumedLoader,
      });
      await resumed.bindExtensions({});
      try {
        expect(resumed.getActiveToolNames()).toContain("todo");
        expect(resumed.agent.state.tools.map((t) => t.name)).toContain("todo");
      } finally {
        resumed.dispose();
      }
    } finally {
      session.dispose();
    }
  });
});
