import { execFile } from "node:child_process";
import { existsSync, promises as fs } from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { promisify } from "node:util";
import { afterEach, describe, expect, it } from "vitest";

const CLACK_BIN = new URL("../clack/.clack-out/ut-todo", import.meta.url).pathname;
const NODE_BIN = new URL("../bin/ut-todo", import.meta.url).pathname;
const run = promisify(execFile);

const tempDirs: string[] = [];
async function tempDir(): Promise<string> {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), "ultraplan-clack-"));
  tempDirs.push(dir);
  return dir;
}

function cleanEnv(extra: Record<string, string> = {}) {
  const env = { ...process.env } as Record<string, string | undefined>;
  delete env.CLAUDE_CODE_SESSION_ID;
  delete env.UT_TODO_SESSION;
  env.ULTRAPLAN_NO_UPDATE_CHECK = "1";
  return { ...env, ...extra };
}

afterEach(async () => {
  await Promise.all(tempDirs.splice(0).map((dir) => fs.rm(dir, { recursive: true, force: true })));
});

describe.skipIf(!existsSync(CLACK_BIN))("ut-todo native Clack parity", () => {
  it("matches Node CLI output, namespace hash, TODO.md, and todo.json byte-for-byte", async () => {
    const cwd = await tempDir();
    const env = cleanEnv();

    const nInit = await run(process.execPath, [NODE_BIN, "init", "Inspect:read code,map callers", "Build:ship"], { cwd, env });
    const nBlk = await run(process.execPath, [NODE_BIN, "block", "ship", "--reason", "waiting"], { cwd, env });
    const storeN = (await fs.readdir(path.join(cwd, ".steak-pi", "todo")))[0];
    const mdN = await fs.readFile(path.join(cwd, ".steak-pi", "todo", storeN, "TODO.md"), "utf8");
    const jsonN = JSON.parse(await fs.readFile(path.join(cwd, ".steak-pi", "todo", storeN, "todo.json"), "utf8"));

    await fs.rm(path.join(cwd, ".steak-pi"), { recursive: true, force: true });

    const cInit = await run(CLACK_BIN, ["init", "Inspect:read code,map callers", "Build:ship"], { cwd, env });
    const cBlk = await run(CLACK_BIN, ["block", "ship", "--reason", "waiting"], { cwd, env });
    const storeC = (await fs.readdir(path.join(cwd, ".steak-pi", "todo")))[0];
    const mdC = await fs.readFile(path.join(cwd, ".steak-pi", "todo", storeC, "TODO.md"), "utf8");
    const jsonC = JSON.parse(await fs.readFile(path.join(cwd, ".steak-pi", "todo", storeC, "todo.json"), "utf8"));

    expect(cInit.stdout).toBe(nInit.stdout);
    expect(cBlk.stdout).toBe(nBlk.stdout);
    expect(storeC).toBe(storeN);
    expect(mdC).toBe(mdN);
    expect(jsonC).toEqual(jsonN);
  });

  it("handles lookup misses, malformed JSON, stale lock recovery, and --version", async () => {
    const cwd = await tempDir();
    const env = cleanEnv();
    const { version } = JSON.parse(await fs.readFile(new URL("../package.json", import.meta.url), "utf8"));
    const ver = await run(CLACK_BIN, ["--version"], { cwd, env });
    expect(ver.stdout).toBe(`ut-todo ${version}\n`);
    expect(existsSync(path.join(cwd, ".steak-pi"))).toBe(false);

    await run(CLACK_BIN, ["init", "Only:task one"], { cwd, env });
    await expect(run(CLACK_BIN, ["done", "nope"], { cwd, env })).rejects.toMatchObject({
      code: 2,
      stderr: expect.stringContaining("ut-todo: unknown task: nope — known tasks: task one"),
    });
    await expect(run(CLACK_BIN, ["json", "{bad}"], { cwd, env })).rejects.toMatchObject({ code: 2 });

    const store = (await fs.readdir(path.join(cwd, ".steak-pi", "todo")))[0];
    const lock = path.join(cwd, ".steak-pi", "todo", store, ".lock");
    await fs.writeFile(lock, "");
    const stale = new Date(Date.now() - 60000);
    await fs.utimes(lock, stale, stale);
    const done = await run(CLACK_BIN, ["done", "task one"], { cwd, env });
    expect(done.stdout).toContain("Overall: 1/1 done.");
    expect(existsSync(lock)).toBe(false);
  });
});
