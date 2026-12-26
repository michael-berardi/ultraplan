// ut-todo — native Clack CLI for UltraPlan durable phased task progress.
// Formally contract-verified state machine, byte-for-byte
// compatible with UltraPlan's .steak-pi/todo/<sha256>/{todo.json, TODO.md} store.

mod j;
mod core;
mod store;
mod update;

fn usage() -> String {
    "ut-todo — durable phased task progress for any agent with a shell.\n\n  ut-todo init 'Phase:item one,item two' 'Phase:task'\n  ut-todo start|done|drop|block|unblock|rm TASK [TASK ...] [--reason TEXT]\n  ut-todo append PHASE TASK [TASK ...]\n  ut-todo view\n  ut-todo json '{\"op\":\"view\"}'          # any native tool op, verbatim\n  ut-todo --session NAME ...            # separate list for a named session\n  ut-todo --cwd DIR ...                 # target project directory\n  ut-todo update [--check|--skip]       # newer release; see ut-todo update --help\n  ut-todo --version                     # print the installed version (also: ut-todo version)\n\nOne store per project directory, shared with Steak Pi's native todo tool:\n<cwd>/.steak-pi/todo/<hash>/{todo.json,TODO.md}."
}

fn fail(msg: String, code: i32) {
    std::io::eprintln(format!("ut-todo: {}", msg));
    std::process::exit(code);
}

fn parse_init_specs(rest: Vec<String>) -> Json {
    if rest.len() == 0 { fail("init needs at least one phase", 2); }
    let phases = j::arr();
    let mut i: usize = 0;
    while i < rest.len() {
        let spec = rest[i].clone();
        let sep = spec.find(":");
        if sep < 0 { fail("init phases are 'Phase:item one,item two'", 2); }
        let name = spec.slice(0, sep as usize).trim();
        if name == "" { fail("init phases are 'Phase:item one,item two'", 2); }
        let raw_items = spec.slice((sep as usize) + 1, spec.len());
        let parts = raw_items.split(",");
        let items = j::arr();
        let mut k: usize = 0;
        while k < parts.len() {
            let item = parts[k].trim();
            if item != "" { items.push(j::strval(item)); }
            k = k + 1;
        }
        let ph = j::obj();
        j::put(&ph, "phase", name);
        ph.set("items", items);
        phases.push(ph);
        i = i + 1;
    }
    let op = j::obj();
    j::put(&op, "op", "init");
    op.set("list", phases);
    op
}

fn parse_op(rest: Vec<String>) -> Json {
    if rest.len() == 0 {
        println!("{}", usage());
        std::process::exit(0);
    }
    let op_name = rest[0].clone();
    let mut args: Vec<String> = Vec::new();
    let mut reason = String::new();
    let mut has_reason = false;
    let mut i: usize = 1;
    while i < rest.len() {
        if rest[i] == "--reason" {
            if i + 1 >= rest.len() { fail("--reason requires text", 2); }
            reason = rest[i + 1].clone();
            has_reason = true;
            i = i + 2;
        } else {
            args.push(rest[i].clone());
            i = i + 1;
        }
    }
    if op_name == "json" {
        if args.len() != 1 { fail("json takes exactly one JSON object", 2); }
        let raw_json = args[0].clone();
        let parsed = std::json::parse(raw_json);
        if !parsed.is_ok() { fail("invalid JSON", 2); return j::obj(); }
        let val: Json = parsed.unwrap();
        if !val.is_object() || !val.has("op") || !val.get("op").is_str() {
            fail("json must be an object with an op", 2);
        }
        return val;
    }
    if op_name == "view" {
        let o = j::obj();
        j::put(&o, "op", "view");
        return o;
    }
    if op_name == "init" {
        return parse_init_specs(args);
    }
    if op_name == "append" {
        if args.len() < 2 { fail("append needs PHASE and at least one TASK", 2); }
        let items = j::arr();
        let mut k: usize = 1;
        while k < args.len() { items.push(j::strval(args[k].clone())); k = k + 1; }
        let o = j::obj();
        j::put(&o, "op", "append");
        j::put(&o, "phase", args[0].clone());
        o.set("items", items);
        return o;
    }
    if op_name == "start" || op_name == "done" || op_name == "drop" || op_name == "block" || op_name == "unblock" || op_name == "rm" {
        if args.len() == 0 { fail(format!("{} needs at least one task", op_name), 2); }
        let items = j::arr();
        let mut k: usize = 0;
        while k < args.len() { items.push(j::strval(args[k].clone())); k = k + 1; }
        let o = j::obj();
        j::put(&o, "op", op_name);
        o.set("items", items);
        if has_reason { j::put(&o, "reason", reason); }
        return o;
    }
    fail(format!("unknown op \"{}\"; see ut-todo --help", op_name), 2);
    j::obj()
}

fn parse_cli(argv: Vec<String>) -> Json {
    if argv.len() <= 1 || argv[1] == "-h" || argv[1] == "--help" {
        println!("{}", usage());
        std::process::exit(0);
    }
    if argv[1] == "--version" || argv[1] == "version" {
        println!("ut-todo {}", j::version());
        std::process::exit(0);
    }
    let mut session = String::new();
    let mut has_session = false;
    let mut cwd = String::new();
    let mut rest: Vec<String> = Vec::new();
    let mut i: usize = 1;
    while i < argv.len() {
        let a = argv[i].clone();
        if a == "--session" {
            if i + 1 >= argv.len() || argv[i + 1] == "" { fail("--session requires a name", 2); }
            if has_session { fail("--session given more than once", 2); }
            session = argv[i + 1].clone();
            has_session = true;
            i = i + 2;
        } else if a.starts_with("--session=") {
            let v = a.slice(10, a.len());
            if v == "" { fail("--session requires a name", 2); }
            if has_session { fail("--session given more than once", 2); }
            session = v;
            has_session = true;
            i = i + 1;
        } else if a == "--cwd" {
            if i + 1 >= argv.len() || argv[i + 1] == "" { fail("--cwd requires a directory", 2); }
            cwd = argv[i + 1].clone();
            i = i + 2;
        } else if a.starts_with("--cwd=") {
            cwd = a.slice(6, a.len());
            if cwd == "" { fail("--cwd requires a directory", 2); }
            i = i + 1;
        } else {
            rest.push(a);
            i = i + 1;
        }
    }
    let op = parse_op(rest);
    let out = j::obj();
    out.set("op", op);
    j::put(&out, "session", session);
    j::put(&out, "cwd", cwd);
    out
}

fn main() {
    store::init_umask();
    let argv = std::env::args();
    if argv.len() > 1 && argv[1] == "update" {
        let mut rest: Vec<String> = Vec::new();
        let mut i: usize = 2;
        while i < argv.len() { rest.push(argv[i].clone()); i = i + 1; }
        std::process::exit(update::run(rest));
    }
    // json ops stay quiet: their output is read by programs.
    let quiet = argv.len() > 1 && argv[1] == "json";
    let cli = parse_cli(argv);
    let op = j::field(&cli, "op");
    let resolved = store::resolve_store_dir(j::text(&cli, "session"), j::text(&cli, "cwd"));
    if !resolved.get("ok").as_bool() {
        fail(j::text(&resolved, "error"), resolved.get("exit_code").as_i64() as i32);
    }
    let dir = j::text(&resolved, "dir");
    let lock = store::acquire_lock(dir.clone());
    if lock == "" {
        fail(format!("timed out waiting for the ut-todo lock ({}/.lock)", dir), 2);
    }
    let loaded = store::load_state(dir.clone());
    if !loaded.get("ok").as_bool() {
        store::release_lock(lock.clone());
        fail(j::text(&loaded, "error"), 2);
    }
    let state = j::field(&loaded, "state");
    if j::text(&op, "op") == "view" {
        let rendered = core::render(&state);
        store::release_lock(lock.clone());
        println!("{}", rendered);
        update::after_command(dir, quiet);
        return;
    }
    let res = core::apply_op(&state, &op);
    if !res.get("ok").as_bool() {
        let msg = core::enrich_error(j::text(&res, "error"), &state);
        store::release_lock(lock.clone());
        fail(msg, 2);
    }
    let next_state = j::field(&res, "state");
    let output = j::text(&res, "output");
    if !store::persist_state(dir.clone(), &next_state, output.clone()) {
        store::release_lock(lock.clone());
        fail("failed to persist todo state", 1);
    }
    store::release_lock(lock.clone());
    println!("{}", output);
    update::after_command(dir, quiet);
}
