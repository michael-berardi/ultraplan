// Durable private store matching UltraPlan / Steak Pi byte-for-byte:
// <cwd>/.steak-pi/todo/<sha256(JSON.stringify([sessionFile, sessionId]))>/{todo.json, TODO.md}
// Owner-only permissions (0700 dirs, 0600 files), exclusive lock with 30s stale recovery,
// and atomic write order (TODO.md first, todo.json second).

extern "C" {
    #[axiom] fn ut_umask_private();
    #[axiom] fn ut_chmod_path(path: String, mode: i32) -> i32;
    #[axiom] fn ut_try_lock(path: String, stale_ms: i64) -> i32;
    #[axiom] fn ut_unlock(path: String);
}

pub fn init_umask() {
    unsafe { ut_umask_private(); }
}

fn is_hex(b: i64) -> bool {
    (b >= 48 && b <= 57) || (b >= 97 && b <= 102) || (b >= 65 && b <= 70)
}

pub fn is_uuid(s: String) -> bool {
    let b = s.as_bytes();
    if b.len() != 36 { return false; }
    let mut i: usize = 0;
    while i < 36 {
        let v = b[i] as i64;
        if i == 8 || i == 13 || i == 18 || i == 23 {
            if v != 45 { return false; }
        } else if !is_hex(v) {
            return false;
        }
        i = i + 1;
    }
    true
}

fn claude_session_cwd(transcript: String) -> String {
    let raw = std::fs::read_to_string(transcript);
    if raw.is_err() { return ""; }
    let s = raw.unwrap();
    let lim: usize = 262144;
    let prefix = if s.len() > lim { s.slice(0, lim) } else { s };
    let lines = prefix.split("\n");
    let mut i: usize = 0;
    while i < lines.len() {
        let line = lines[i].trim();
        if line.starts_with("{") && line.contains("\"cwd\"") {
            let parsed = std::json::parse(line);
            if parsed.is_ok() {
                let obj: Json = parsed.unwrap();
                let c = j::text(&obj, "cwd");
                if c.starts_with("/") { return c; }
            }
        }
        i = i + 1;
    }
    ""
}

/// Resolve Claude Code session owner fail-closed when CLAUDE_CODE_SESSION_ID is set.
/// Returns { ok, active, error, sessionFile, sessionId, cwd }.
fn resolve_claude_owner(fallback_cwd: String) -> Json {
    let out = j::obj();
    out.set("ok", j::flag(true));
    out.set("active", j::flag(false));
    let sid = j::env("CLAUDE_CODE_SESSION_ID").trim();
    if sid == "" { return out; }
    out.set("active", j::flag(true));
    if !is_uuid(sid.clone()) {
        out.set("ok", j::flag(false));
        j::put(&out, "error", format!("CLAUDE_CODE_SESSION_ID is not a session id: {}", sid));
        return out;
    }
    let cfg_dir = j::env("CLAUDE_CONFIG_DIR").trim();
    let base = if cfg_dir != "" { cfg_dir } else {
        let home = std::fs::canonicalize(std::env::home_dir());
        std::path::join(home, ".claude")
    };
    let projects = std::path::join(base, "projects");
    let entries = std::fs::read_dir(projects.clone());
    if entries.is_err() {
        out.set("ok", j::flag(false));
        j::put(&out, "error", "Claude Code session detected but its projects directory is not readable; run ut-todo inside the Claude session");
        return out;
    }
    let dirs = entries.unwrap();
    let mut matches: Vec<String> = Vec::new();
    let cap: usize = 4096;
    let lim = if dirs.len() > cap { cap } else { dirs.len() };
    let mut i: usize = 0;
    while i < lim {
        let cand = std::path::join(std::path::join(projects.clone(), dirs[i].clone()), format!("{}.jsonl", sid));
        if std::fs::is_file(cand.clone()) { matches.push(cand); }
        i = i + 1;
    }
    if matches.len() != 1 {
        out.set("ok", j::flag(false));
        j::put(&out, "error", "the transcript for this Claude session is not uniquely on disk yet; retry after the first reply");
        return out;
    }
    let real = std::fs::canonicalize(matches[0].clone());
    let mut cwd = claude_session_cwd(matches[0].clone());
    if cwd == "" { cwd = j::env("CLAUDE_PROJECT_DIR").trim(); }
    if cwd == "" { cwd = fallback_cwd; }
    j::put(&out, "sessionFile", real);
    j::put(&out, "sessionId", sid);
    j::put(&out, "cwd", cwd);
    out
}

pub fn namespace_hash(session_file: String, session_id: String) -> String {
    let pair = j::arr();
    pair.push(j::strval(session_file));
    pair.push(j::strval(session_id));
    std::crypto::sha256::str(j::dump(&pair))
}

/// Returns { ok, exit_code, error, dir }.
pub fn resolve_store_dir(explicit_session: String, explicit_cwd: String) -> Json {
    let out = j::obj();
    out.set("ok", j::flag(true));
    let mut cwd = explicit_cwd.trim();
    if cwd == "" { cwd = std::env::current_dir(); }
    else if std::fs::is_dir(cwd.clone()) { cwd = std::fs::canonicalize(cwd); }
    let mut session_name = explicit_session;
    if session_name == "" { session_name = j::env("UT_TODO_SESSION"); }
    let mut sf = cwd.clone();
    let mut sid = String::from("ut-todo");
    let mut root_cwd = cwd.clone();
    if session_name != "" {
        sid = format!("session:{}", session_name);
    } else {
        let cl = resolve_claude_owner(cwd.clone());
        if !cl.get("ok").as_bool() {
            out.set("ok", j::flag(false));
            out.set("exit_code", j::num(3));
            j::put(&out, "error", j::text(&cl, "error"));
            return out;
        }
        if cl.get("active").as_bool() {
            sf = j::text(&cl, "sessionFile");
            sid = j::text(&cl, "sessionId");
            root_cwd = j::text(&cl, "cwd");
        }
    }
    let ns = namespace_hash(sf, sid);
    let dir = std::path::join(std::path::join(std::path::join(root_cwd, ".steak-pi"), "todo"), ns);
    j::put(&out, "dir", dir);
    out
}

pub fn ensure_private_dirs(dir: String) -> bool {
    if std::fs::create_dir_all(dir.clone()).is_err() { return false; }
    let todo_dir = std::path::parent(dir.clone());
    let base_dir = std::path::parent(todo_dir.clone());
    let _ = unsafe { ut_chmod_path(base_dir, 448) };
    let _ = unsafe { ut_chmod_path(todo_dir, 448) };
    let _ = unsafe { ut_chmod_path(dir, 448) };
    true
}

pub fn acquire_lock(dir: String) -> String {
    if !ensure_private_dirs(dir.clone()) { return ""; }
    let lock = std::path::join(dir, ".lock");
    let mut attempt: i64 = 0;
    while attempt < 100 {
        let rc = unsafe { ut_try_lock(lock.clone(), 30000) };
        if rc == 1 { return lock; }
        if rc < 0 { return ""; }
        std::time::sleep_ms(50);
        attempt = attempt + 1;
    }
    ""
}

pub fn release_lock(lock: String) {
    if lock != "" { unsafe { ut_unlock(lock); } }
}

fn validate_state(val: &Json) -> bool {
    if !val.is_object() || !val.has("phases") { return false; }
    let phases = j::field(val, "phases");
    if !phases.is_array() { return false; }
    let mut pi: usize = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        if !ph.is_object() || !ph.has("name") || !ph.get("name").is_str() || !ph.has("items") || !ph.get("items").is_array() {
            return false;
        }
        let items = j::field(&ph, "items");
        let mut ii: usize = 0;
        while ii < items.len() {
            let it = j::item(&items, ii);
            if !it.is_object() || !it.has("content") || !it.get("content").is_str() || !it.has("status") || !it.get("status").is_str() {
                return false;
            }
            if !core::is_valid_status(j::text(&it, "status")) { return false; }
            if it.has("reason") && !it.get("reason").is_null() && !it.get("reason").is_str() { return false; }
            ii = ii + 1;
        }
        pi = pi + 1;
    }
    true
}

/// Returns { ok, state, error }.
pub fn load_state(dir: String) -> Json {
    let out = j::obj();
    let path = std::path::join(dir, "todo.json");
    if !std::fs::exists(path.clone()) {
        out.set("ok", j::flag(true));
        out.set("state", std::json::parse("{\"phases\":[]}").unwrap());
        return out;
    }
    let raw = std::fs::read_to_string(path);
    if raw.is_err() {
        out.set("ok", j::flag(false));
        j::put(&out, "error", "cannot read persisted todo state");
        return out;
    }
    let parsed = std::json::parse(raw.unwrap());
    if parsed.is_err() {
        out.set("ok", j::flag(false));
        j::put(&out, "error", "persisted todo state is malformed: invalid JSON");
        return out;
    }
    let val: Json = parsed.unwrap();
    if !validate_state(&val) {
        out.set("ok", j::flag(false));
        j::put(&out, "error", "persisted todo state is malformed");
        return out;
    }
    out.set("ok", j::flag(true));
    out.set("state", val);
    out
}

/// Same atomic write order as UltraPlan / Steak Pi: TODO.md lands first, todo.json second.
pub fn persist_state(dir: String, state: &Json, output: String) -> bool {
    if !ensure_private_dirs(dir.clone()) { return false; }
    let md_path = std::path::join(dir.clone(), "TODO.md");
    let json_path = std::path::join(dir, "todo.json");
    let md_body = format!("# TODO\n\n{}\n", output);
    if std::fs::write_atomic(md_path.clone(), md_body).is_err() { return false; }
    let _ = unsafe { ut_chmod_path(md_path, 384) };
    if std::fs::write_atomic(json_path.clone(), j::dump(state)).is_err() { return false; }
    let _ = unsafe { ut_chmod_path(json_path, 384) };
    true
}

#[test]
fn store_namespace_is_the_sha256_of_the_json_pair() {
    let h = namespace_hash("/tmp/demo", "ut-todo");
    // The store name shared with Steak Pi: sha256 of ["/tmp/demo","ut-todo"].
    assert_eq!(h, std::crypto::sha256::str("[\"/tmp/demo\",\"ut-todo\"]"));
    assert_eq!(h.len(), 64);
    assert!(is_uuid("123e4567-e89b-12d3-a456-426614174000"));
    assert!(!is_uuid("not-a-uuid"));
}
