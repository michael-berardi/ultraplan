// Update contract v1 (docs/updates.md). One anonymous GET at most once a day, from a detached process, only for a
// person at a terminal. An install runs the release's own installer after checking it against SHA256SUMS.

use crate::j;

extern "C" {
    #[axiom] fn ut_at_terminal() -> i32;
    #[axiom] fn ut_stdin_terminal() -> i32;
}

const REPO: &str = "michael-berardi/ultraplan";

fn day() -> i64 { 86400000 }

/// `x.y.z` (optional leading v) and nothing else: no other tag is offered or installed.
pub fn stable(version: String) -> String {
    let mut t = version.trim();
    if t.starts_with("v") { t = t.slice(1, t.len()); }
    let parts = t.split(".");
    if parts.len() != 3 { return ""; }
    let mut i: usize = 0;
    while i < 3 {
        let digits = parts[i].as_bytes();
        if digits.len() == 0 || digits.len() > 9 { return ""; }
        let mut k: usize = 0;
        while k < digits.len() {
            if digits[k] < 48 || digits[k] > 57 { return ""; }
            k = k + 1;
        }
        i = i + 1;
    }
    t
}

/// Strictly newer stable release.
pub fn newer(candidate: String, current: String) -> bool {
    let a = stable(candidate);
    let b = stable(current);
    if a == "" || b == "" { return false; }
    let x = a.split(".");
    let y = b.split(".");
    let mut i: usize = 0;
    while i < 3 {
        let l = x[i].parse_i64().unwrap_or(0);
        let r = y[i].parse_i64().unwrap_or(0);
        if l != r { return l > r; }
        i = i + 1;
    }
    false
}

fn sh(script: String, given: Vec<String>, timeout_ms: i64) -> ProcessOutput {
    let mut args: Vec<String> = Vec::new();
    args.push("-c");
    args.push(script);
    args.push("ut-todo");
    let mut i: usize = 0;
    while i < given.len() { args.push(given[i].clone()); i = i + 1; }
    std::process::run_timeout("/bin/sh", args, std::env::current_dir(), timeout_ms)
}

fn list(a: String) -> Vec<String> {
    let mut v: Vec<String> = Vec::new();
    v.push(a);
    v
}

fn cache_dir() -> String {
    let explicit = j::env("ULTRAPLAN_CACHE_DIR");
    if explicit != "" { return explicit; }
    let home = std::env::home_dir();
    if std::env::os() == "macos" { return std::path::join(home, "Library/Caches/ultraplan"); }
    let xdg = j::env("XDG_CACHE_HOME");
    std::path::join(if xdg != "" { xdg } else { std::path::join(home, ".cache") }, "ultraplan")
}

fn cache_file(name: String) -> String { std::path::join(cache_dir(), name) }

fn read_state() -> Json {
    let raw = std::fs::read_to_string(cache_file("update.json"));
    if raw.is_err() { return j::obj(); }
    let parsed = std::json::parse(raw.unwrap());
    if parsed.is_err() { return j::obj(); }
    let v: Json = parsed.unwrap();
    if v.is_object() { v } else { j::obj() }
}

// Owner-only: the program's umask is 077, so the folder is 0700 and the file 0600.
fn write_state(state: &Json) -> bool {
    if !cache_dir().starts_with("/") { return false; }
    if std::fs::create_dir_all(cache_dir()).is_err() { return false; }
    std::fs::write_atomic(cache_file("update.json"), format!("{}\n", j::dump(state))).is_ok()
}

fn save(key: String, value: Json) {
    let state = read_state();
    state.set(key, value);
    if !write_state(&state) { die(format!("cannot write {}", cache_file("update.json"))); }
}

fn die(msg: String) {
    std::io::eprintln(format!("ut-todo: {}", msg));
    std::process::exit(1);
}

fn checks_on(state: &Json) -> bool { !state.has("checks") || j::truth(state, "checks") }

// Never in scripts, CI or agent shells, or when turned off.
fn quiet_run(state: &Json) -> bool {
    let off = j::env("UT_TODO_NO_UPDATE_CHECK");
    (off != "" && off != "0") || !checks_on(state) || j::env("CI") != "" || j::env("CLAUDECODE") != ""
        || j::env("CLAUDE_CODE_SESSION_ID") != "" || unsafe { ut_at_terminal() } != 1
}

fn download(url: String, seconds: i64) -> ProcessOutput {
    let mut args: Vec<String> = Vec::new();
    args.push(url);
    args.push(format!("{}", seconds));
    sh("curl -fsSL -m \"$2\" -H 'User-Agent: ut-todo-update-check' \"$1\"", args, seconds * 1000 + 2000)
}

// Asks for the newest release and records the answer, or why there is none. Returns { version, notes } or { error }.
fn refresh() -> Json {
    let mut url = j::env("UT_TODO_UPDATE_API");
    if url == "" { url = format!("https://api.github.com/repos/{}/releases/latest", REPO); }
    let out = j::obj();
    let res = download(url, 4);
    if !res.ok {
        let why = res.stderr_str.trim();
        j::put(&out, "error", if why != "" { why } else { String::from("no answer within 4 s") });
    } else {
        let parsed = std::json::parse(res.stdout_str);
        if parsed.is_err() {
            j::put(&out, "error", "the release record is not JSON");
        } else {
            let answer: Json = parsed.unwrap();
            let pre = j::truth(&answer, "draft") || j::truth(&answer, "prerelease");
            j::put(&out, "version", if pre { String::new() } else { stable(j::text(&answer, "tag_name")) });
            j::put(&out, "notes", j::text(&answer, "body"));
        }
    }
    let state = read_state();
    state.set("checkedAt", j::num(std::time::unix_ms()));
    if out.has("error") {
        j::put(&state, "error", j::text(&out, "error"));
    } else {
        state.set("error", j::parse_json("null"));
        j::put(&state, "latest", j::text(&out, "version"));
    }
    let _ = write_state(&state);
    out
}

fn latest_or_die() -> Json {
    let rel = refresh();
    if rel.has("error") { die(format!("update check failed: {}", j::text(&rel, "error"))); }
    rel
}

// The program as installed: { home, release } for an installer copy (<home>/app/release-<v>/bin/ut-todo), else {}.
fn installed() -> Json {
    let out = j::obj();
    let args = std::env::args();
    let me = std::fs::canonicalize(args[0].clone());
    let bin = std::path::parent(me.clone());
    let release = std::path::parent(bin.clone());
    let app = std::path::parent(release.clone());
    if release == format!("{}/release-{}", app, j::version()) && me == format!("{}/bin/ut-todo", release) && app.ends_with("/app") {
        j::put(&out, "home", std::path::parent(app));
        j::put(&out, "release", release);
    }
    out
}

fn manual_hint() -> String {
    String::from("this copy was not installed by install.sh; update a source checkout with git pull and build it again, or run the install command from the README")
}

fn shim_path() -> String {
    let shim = j::env("ULTRAPLAN_SHIM");
    if shim != "" { return shim; }
    let bin = j::env("ULTRAPLAN_BIN_DIR");
    std::path::join(if bin != "" { bin } else { std::path::join(std::env::home_dir(), ".local/bin") }, "ut-todo")
}

const INSTALL: &str = "set -eu; base=$1; work=$(mktemp -d \"${TMPDIR:-/tmp}/ut-todo-update.XXXXXX\"); trap 'rm -rf \"$work\"' EXIT; trap 'exit 1' HUP INT TERM; curl -fsSL -m 60 \"$base/SHA256SUMS\" -o \"$work/SHA256SUMS\"; curl -fsSL -m 60 \"$base/install.sh\" -o \"$work/install.sh\"; want=$(awk '$2 == \"install.sh\" || $2 == \"*install.sh\" { print $1; exit }' \"$work/SHA256SUMS\"); [ -n \"$want\" ] || { echo 'SHA256SUMS has no entry for install.sh; nothing was installed' >&2; exit 1; }; if command -v sha256sum >/dev/null 2>&1; then got=$(sha256sum \"$work/install.sh\" | cut -d' ' -f1); else got=$(shasum -a 256 \"$work/install.sh\" | cut -d' ' -f1); fi; [ \"$got\" = \"$want\" ] || { echo 'checksum mismatch for install.sh; nothing was installed' >&2; exit 1; }; ULTRAPLAN_RELEASE_BASE=$base ULTRAPLAN_HOME=$2 ULTRAPLAN_BIN_DIR=$3 ULTRAPLAN_KEEP_PREVIOUS=$4 sh \"$work/install.sh\" >&2";

// Installs `version`. The answer is what went wrong, or "".
fn install(version: String) -> String {
    let at = installed();
    if !at.has("home") { return manual_hint(); }
    let mut base = j::env("ULTRAPLAN_RELEASE_BASE");
    if base == "" { base = format!("https://github.com/{}/releases/download/v{}", REPO, version); }
    let mut args: Vec<String> = Vec::new();
    args.push(base);
    args.push(j::text(&at, "home"));
    args.push(std::path::parent(shim_path()));
    args.push(j::version());
    let res = sh(INSTALL, args, 300000);
    if !res.ok {
        let why = res.stderr_str.trim();
        return if why != "" { why } else { String::from("the installer did not finish") };
    }
    let record = j::obj();
    j::put(&record, "from", j::version());
    j::put(&record, "version", version);
    save("rollback", record);
    ""
}

fn roll_back() {
    let at = installed();
    if !at.has("home") { die(manual_hint()); }
    let mut args: Vec<String> = Vec::new();
    args.push(j::text(&at, "release"));
    args.push(shim_path());
    let res = sh("set -eu; rel=$1; prev=$rel.previous; app=${rel%/*}; [ -x \"$prev/bin/ut-todo\" ] || { echo 'there is no earlier release to restore' >&2; exit 1; }; got=$(\"$prev/bin/ut-todo\" --version) || { echo 'the earlier release does not start' >&2; exit 1; }; old=${got#ut-todo }; grep -q '# ultraplan-installer-shim' \"$2\" || { echo \"$2 is not the installed wrapper\" >&2; exit 1; }; rm -rf \"$app/release-$old\"; mv \"$prev\" \"$app/release-$old\"; printf '#!/bin/sh\\n# ultraplan-installer-shim\\nexport ULTRAPLAN_SHIM=\"%s\"\\nexec \"%s\" \"$@\"\\n' \"$2\" \"$app/release-$old/bin/ut-todo\" > \"$2.tmp.$$\"; chmod 755 \"$2.tmp.$$\"; mv -f \"$2.tmp.$$\" \"$2\"; rm -rf \"$rel\"; printf %s \"$old\"", args, 30000);
    if !res.ok { die(res.stderr_str.trim()); }
    save("skip", j::strval(j::version()));
    println!("restored ut-todo {}; {} is skipped", res.stdout_str.trim(), j::version());
}

fn log(line: String) {
    let path = cache_file("update.log");
    let old = std::fs::read_to_string(path.clone());
    let mut kept = if old.is_ok() { old.unwrap() } else { String::new() };
    // One bounded file: past 200 KB it starts over.
    if kept.len() > 200000 { kept = String::new(); }
    let body = if line.len() > 2000 { line.slice(0, 2000) } else { line };
    let _ = std::fs::write_atomic(path, format!("{}{} {}\n", kept, std::time::unix_ms(), body));
}

// Started by `after_command`: looks for a release and, only if the user turned that on, installs it.
fn background() {
    sweep_install();
    let rel = refresh();
    if rel.has("error") { return; }
    let latest = j::text(&rel, "version");
    let state = read_state();
    if !j::truth(&state, "auto") || !newer(latest.clone(), j::version()) || j::text(&state, "skip") == latest
        || j::text(&state, "autoFailed") == latest { return; }
    let wrong = install(latest.clone());
    if wrong == "" {
        log(format!("installed {}", latest));
    } else {
        save("autoFailed", j::strval(latest.clone()));
        log(format!("{} was not installed: {}", latest, wrong));
    }
}

// Debris of a killed install, and an install log nobody added to for a week.
fn sweep_install() {
    let at = installed();
    let mut args: Vec<String> = Vec::new();
    args.push(cache_dir());
    args.push(j::text(&at, "home"));
    args.push(std::path::parent(shim_path()));
    let _ = sh("find \"$1\" -maxdepth 1 -name 'update.log' -mtime +7 -delete; find \"$1\" -maxdepth 1 -name '.clack-*.tmp' -mmin +60 -delete; if [ -n \"$2\" ]; then find \"$2/app\" -maxdepth 1 -name 'release-*.tmp' -mmin +60 -exec rm -rf {} +; find \"$3\" -maxdepth 1 -name 'ut-todo.tmp.*' -mmin +60 -delete; fi; find \"${TMPDIR:-/tmp}\" -maxdepth 1 \\( -name 'ultraplan-install.*' -o -name 'ut-todo-update.*' \\) -mtime +0 -exec rm -rf {} +", args, 10000);
}

// Crash leftovers of atomic writes in the plan folder, older than an hour.
fn sweep_store(dir: String) {
    let entries = std::fs::read_dir(dir.clone());
    if entries.is_err() { return; }
    let names = entries.unwrap();
    let mut i: usize = 0;
    while i < names.len() {
        if names[i].starts_with(".clack-") && names[i].ends_with(".tmp") {
            let _ = sh("find \"$1\" -maxdepth 1 -name '.clack-*.tmp' -mmin +60 -delete", list(dir), 5000);
            return;
        }
        i = i + 1;
    }
}

/// After a successful plan command: debris goes, the rollback copy retires (this release has now run), and a person at
/// a terminal hears about a newer release at most once a day. Never fails the command and never waits for the network.
pub fn after_command(dir: String, json_op: bool) {
    sweep_store(dir);
    let at = installed();
    if at.has("release") {
        let prev = format!("{}.previous", j::text(&at, "release"));
        if std::fs::is_dir(prev.clone()) { let _ = sh("rm -rf \"$1\"", list(prev), 10000); }
    }
    let state = read_state();
    if json_op || quiet_run(&state) { return; }
    let now = std::time::unix_ms();
    let checked = j::int(&state, "checkedAt");
    if checked <= 0 || checked > now || now - checked >= day() {
        // Recorded first, so commands started together send one request.
        state.set("checkedAt", j::num(now));
        if !write_state(&state) { return; }
        let args = std::env::args();
        let _ = sh("nohup \"$1\" update --background </dev/null >/dev/null 2>&1 &", list(std::fs::canonicalize(args[0].clone())), 5000);
    }
    let latest = j::text(&state, "latest");
    if !newer(latest.clone(), j::version()) || j::text(&state, "skip") == latest { return; }
    let shown = j::int(&state, "shownAt");
    if j::text(&state, "shown") == latest && shown <= now && now - shown < day() { return; }
    j::put(&state, "shown", latest.clone());
    state.set("shownAt", j::num(now));
    let _ = write_state(&state);
    std::io::eprintln(format!("ut-todo {} available (you have {}) · run: ut-todo update", latest, j::version()));
    std::io::eprintln("turn on automatic updates: ut-todo update --auto on · skip: ut-todo update --skip");
}

fn ask(question: String, otherwise: bool) -> bool {
    std::io::eprint(question);
    match std::io::read_line() {
        Some(line) => {
            let said = line.trim().to_lower();
            if said == "" { otherwise } else { said.starts_with("y") }
        }
        None => { false }
    }
}

fn usage() -> String {
    String::from("ut-todo update                              # show what is new, then install it\nut-todo update --check                      # exit 0 up to date, 10 update available, 1 check failed\nut-todo update --skip                       # hide this version until a newer release\nut-todo update --auto on|off|status         # automatic installs (off by default)\nut-todo update --auto-check on|off|status   # the daily check (on by default)\nut-todo update --rollback                   # restore the release from before the last update")
}

fn notes_head(body: String) -> String {
    let lines = body.split("\n");
    let mut out = String::new();
    let mut shown: usize = 0;
    let mut i: usize = 0;
    while i < lines.len() && shown < 8 {
        let line = lines[i].trim();
        if line != "" {
            if shown > 0 { out.push_str("\n"); }
            // Release notes come from the network: no terminal control sequences.
            out.push_str(line.replace("\u{1b}", ""));
            shown = shown + 1;
        }
        i = i + 1;
    }
    out
}

/// `ut-todo update ...`; returns the exit code.
pub fn run(args: Vec<String>) -> i32 {
    let flag = if args.len() > 0 { args[0].clone() } else { String::new() };
    let takes_value = flag == "--auto" || flag == "--auto-check";
    let value = if args.len() > 1 { args[1].clone() } else { String::new() };
    if takes_value && (args.len() != 2 || (value != "on" && value != "off" && value != "status")) {
        std::io::eprintln(format!("ut-todo: {} takes on, off or status", flag));
        return 2;
    }
    if !takes_value && args.len() > 1 {
        std::io::eprintln("ut-todo: unexpected arguments; see ut-todo update --help");
        return 2;
    }
    if flag == "-h" || flag == "--help" {
        println!("{}", usage());
    } else if flag == "--auto-check" {
        if value != "status" { save("checks", j::flag(value == "on")); }
        println!("daily update check: {}", if checks_on(&read_state()) { "on" } else { "off" });
    } else if flag == "--auto" {
        if value == "on" && !installed().has("home") { die(format!("automatic updates need an installed copy; {}", manual_hint())); }
        if value != "status" {
            save("auto", j::flag(value == "on"));
            save("autoAsked", j::flag(true));
            save("autoFailed", j::parse_json("null"));
            if value == "off" { let _ = std::fs::remove_file(cache_file("update.log")); }
        }
        println!("automatic updates: {}", if j::truth(&read_state(), "auto") { "on" } else { "off" });
    } else if flag == "--skip" {
        let mut latest = j::text(&read_state(), "latest");
        if !newer(latest.clone(), j::version()) { latest = j::text(&latest_or_die(), "version"); }
        if !newer(latest.clone(), j::version()) {
            println!("ut-todo {} is up to date; nothing to skip", j::version());
        } else {
            save("skip", j::strval(latest.clone()));
            println!("ut-todo {} skipped; a newer release will show a notice again", latest);
        }
    } else if flag == "--rollback" {
        roll_back();
    } else if flag == "--background" {
        background();
    } else if flag == "--check" || flag == "" {
        let rel = latest_or_die();
        let latest = j::text(&rel, "version");
        if !newer(latest.clone(), j::version()) {
            println!("ut-todo {} is up to date", j::version());
            return 0;
        }
        println!("ut-todo {} → {}", j::version(), latest);
        let notes = notes_head(j::text(&rel, "notes"));
        if notes != "" { println!("{}", notes); }
        if flag == "--check" { return 10; }
        if !installed().has("home") { die(manual_hint()); }
        let terminal = unsafe { ut_stdin_terminal() } == 1;
        if terminal && !ask(format!("Install {} now? [Y/n] ", latest), true) {
            println!("not installed");
            return 0;
        }
        let wrong = install(latest.clone());
        if wrong != "" { die(wrong); }
        println!("installed ut-todo {}; it runs from your next command", latest);
        let state = read_state();
        if terminal && !j::truth(&state, "auto") && !j::truth(&state, "autoAsked") {
            let yes = ask("Install future updates automatically? [y/N] ", false);
            save("auto", j::flag(yes));
            save("autoAsked", j::flag(true));
        }
    } else {
        std::io::eprintln(format!("ut-todo: unknown option {}; see ut-todo update --help", flag));
        return 2;
    }
    0
}

#[test]
fn only_stable_newer_releases_count() {
    assert_eq!(stable("v1.2.3"), "1.2.3");
    assert_eq!(stable("1.2.3-rc.1"), "");
    assert_eq!(stable("latest"), "");
    assert!(newer("1.10.0", "1.9.9"));
    assert!(newer("v2.0.0", "1.1.0"));
    assert!(!newer("1.1.0", "1.1.0"));
    assert!(!newer("1.0.8", "1.1.0"));
    assert!(!newer("garbage", "1.1.0"));
}
