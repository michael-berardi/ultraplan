// UltraPlan core — pure, contract-verified phased task state machine (zero I/O).
// Exact Steak Pi / UltraPlan semantics.

/// Map canonical status string to bounded state code: 0=pending, 1=in_progress, 2=done, 3=blocked.
pub fn status_code(s: String) -> i64
    ensures { result >= 0 && result <= 3 }
{
    if s == "in_progress" { return 1; }
    if s == "done" { return 2; }
    if s == "blocked" { return 3; }
    0
}

/// Bounded transition invariant: at most one task can be active (in_progress) at a time.
pub fn next_active_count(active_before: i64, promoted: i64) -> i64
    requires { active_before >= 0 && active_before <= 1 && promoted >= 0 && promoted <= 1 }
    ensures { result >= 0 && result <= 1 }
{
    if active_before == 1 { return 1; }
    if promoted == 1 { return 1; }
    0
}

/// Bounded label truncation count for actionable lookup-miss error hints.
pub fn clamp_shown_labels(total: i64, limit: i64) -> i64
    requires { total >= 0 && limit > 0 }
    ensures { result >= 0 && result <= total && result <= limit }
{
    if total < limit { total } else { limit }
}

/// Bounded progress percentage for phase and overall completion counters.
pub fn progress_pct(done: i64, total: i64) -> i64
    requires { done >= 0 && done <= 1000000 && total >= 0 && total <= 1000000 && done <= total }
    ensures { result >= 0 && result <= 100 }
{
    if total == 0 { return 0; }
    if done == total { return 100; }
    let pct = (done * 100) / total;
    if pct < 0 { return 0; }
    if pct > 100 { return 100; }
    pct
}

pub fn is_valid_status(s: String) -> bool {
    s == "pending" || s == "in_progress" || s == "done" || s == "blocked"
}

fn status_mark(s: String) -> String {
    if s == "done" { return "[x]"; }
    if s == "in_progress" { return "[>]"; }
    if s == "blocked" { return "[!]"; }
    "[ ]"
}

fn ok_res(state: Json, output: String) -> Json {
    let r = j::obj();
    r.set("ok", j::flag(true));
    r.set("state", state);
    j::put(&r, "output", output);
    r
}

fn err_res(msg: String) -> Json {
    let r = j::obj();
    r.set("ok", j::flag(false));
    j::put(&r, "error", msg);
    r
}

/// Pure render..
pub fn render(state: &Json) -> String {
    let phases = j::field(state, "phases");
    let mut total_all: i64 = 0;
    let mut done_all: i64 = 0;
    let mut lines: Vec<String> = Vec::new();
    let mut pi: usize = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        let items = j::field(&ph, "items");
        let mut p_done: i64 = 0;
        let mut ii: usize = 0;
        while ii < items.len() {
            let it = j::item(&items, ii);
            if j::text(&it, "status") == "done" { p_done = p_done + 1; }
            ii = ii + 1;
        }
        let p_total = items.len() as i64;
        total_all = total_all + p_total;
        done_all = done_all + p_done;
        lines.push(format!("{}. {} ({}/{})", (pi as i64) + 1, j::text(&ph, "name"), p_done, p_total));
        ii = 0;
        while ii < items.len() {
            let it = j::item(&items, ii);
            let st = j::text(&it, "status");
            let reason = j::text(&it, "reason");
            let suffix = if st == "blocked" && reason != "" { format!(" — {}", reason) } else { String::new() };
            lines.push(format!("   {} {}{}", status_mark(st), j::text(&it, "content"), suffix));
            ii = ii + 1;
        }
        pi = pi + 1;
    }
    let mut out = String::new();
    if total_all == 0 {
        out.push_str("Todo list is empty. Use init with a phased list.\n");
    }
    let mut li: usize = 0;
    while li < lines.len() {
        out.push_str(lines[li].clone());
        out.push_str("\n");
        li = li + 1;
    }
    out.push_str(format!("Overall: {}/{} done.", done_all, total_all));
    out
}

/// Returns { found: bool, ambiguous: bool, pi: i64, ii: i64 }.
fn find_item(state: &Json, task: String) -> Json {
    let phases = j::field(state, "phases");
    let mut pi: usize = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        let items = j::field(&ph, "items");
        let mut ii: usize = 0;
        while ii < items.len() {
            let it = j::item(&items, ii);
            if j::text(&it, "content") == task {
                let hit = j::obj();
                hit.set("found", j::flag(true));
                hit.set("ambiguous", j::flag(false));
                hit.set("pi", j::num(pi as i64));
                hit.set("ii", j::num(ii as i64));
                return hit;
            }
            ii = ii + 1;
        }
        pi = pi + 1;
    }
    let mut matches: i64 = 0;
    let mut m_pi: i64 = -1;
    let mut m_ii: i64 = -1;
    pi = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        let items = j::field(&ph, "items");
        let mut ii: usize = 0;
        while ii < items.len() {
            let it = j::item(&items, ii);
            if j::text(&it, "content").starts_with(task.clone()) {
                matches = matches + 1;
                m_pi = pi as i64;
                m_ii = ii as i64;
            }
            ii = ii + 1;
        }
        pi = pi + 1;
    }
    let hit = j::obj();
    hit.set("found", j::flag(matches == 1));
    hit.set("ambiguous", j::flag(matches > 1));
    hit.set("pi", j::num(m_pi));
    hit.set("ii", j::num(m_ii));
    hit
}

fn find_phase_idx(state: &Json, name: String) -> i64 {
    let phases = j::field(state, "phases");
    let mut pi: usize = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        if j::text(&ph, "name") == name { return pi as i64; }
        pi = pi + 1;
    }
    -1
}

/// Auto-promote the earliest pending item (phase order) when nothing is in_progress.
fn promote_next(state: Json) -> Json {
    let phases = j::field(&state, "phases");
    let mut any_active = false;
    let mut pi: usize = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        let items = j::field(&ph, "items");
        let mut ii: usize = 0;
        while ii < items.len() {
            if j::text(&j::item(&items, ii), "status") == "in_progress" { any_active = true; }
            ii = ii + 1;
        }
        pi = pi + 1;
    }
    if any_active { return state; }
    let next_phases = j::arr();
    let mut promoted = false;
    pi = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        let items = j::field(&ph, "items");
        let next_items = j::arr();
        let mut ii: usize = 0;
        while ii < items.len() {
            let it = j::item(&items, ii);
            if !promoted && j::text(&it, "status") == "pending" {
                j::put(&it, "status", "in_progress");
                promoted = true;
            }
            next_items.push(it);
            ii = ii + 1;
        }
        ph.set("items", next_items);
        next_phases.push(ph);
        pi = pi + 1;
    }
    let out = j::obj();
    out.set("phases", next_phases);
    out
}

fn same_plan(state: &Json, list: &Json) -> bool {
    let phases = j::field(state, "phases");
    if phases.len() != list.len() { return false; }
    let mut pi: usize = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        let entry = j::item(list, pi);
        if j::text(&entry, "phase") != j::text(&ph, "name") { return false; }
        let p_items = j::field(&ph, "items");
        let e_items = j::field(&entry, "items");
        if p_items.len() != e_items.len() { return false; }
        let mut ii: usize = 0;
        while ii < p_items.len() {
            if j::item(&e_items, ii).as_str() != j::text(&j::item(&p_items, ii), "content") { return false; }
            ii = ii + 1;
        }
        pi = pi + 1;
    }
    true
}

fn validate_init_list(list: &Json) -> String {
    if !list.is_array() || list.len() == 0 {
        return "init requires a non-empty list of phases";
    }
    let mut i: usize = 0;
    while i < list.len() {
        let e = j::item(list, i);
        if !e.is_object() || !e.has("phase") || !e.get("phase").is_str() || !e.has("items") || !e.get("items").is_array() {
            return format!("init phase {} must have a string name and string items", (i as i64) + 1);
        }
        let items = j::field(&e, "items");
        let mut k: usize = 0;
        while k < items.len() {
            if !j::item(&items, k).is_str() {
                return format!("init phase {} must have a string name and string items", (i as i64) + 1);
            }
            k = k + 1;
        }
        i = i + 1;
    }
    ""
}

fn apply_init(state: &Json, list: Json) -> Json {
    let err = validate_init_list(&list);
    if err != "" { return err_res(err); }
    if same_plan(state, &list) {
        let copy = j::copy(state);
        return ok_res(copy.clone(), render(&copy));
    }
    let phases = j::arr();
    let mut i: usize = 0;
    while i < list.len() {
        let e = j::item(&list, i);
        let ph = j::obj();
        j::put(&ph, "name", j::text(&e, "phase"));
        let items = j::arr();
        let raw = j::field(&e, "items");
        let mut k: usize = 0;
        while k < raw.len() {
            let it = j::obj();
            j::put(&it, "content", j::item(&raw, k).as_str());
            j::put(&it, "status", "pending");
            items.push(it);
            k = k + 1;
        }
        ph.set("items", items);
        phases.push(ph);
        i = i + 1;
    }
    let built = j::obj();
    built.set("phases", phases);
    let next = promote_next(built);
    ok_res(next.clone(), render(&next))
}

fn mutate_item_at(state: Json, t_pi: i64, t_ii: i64, op: String, reason: String) -> Json {
    let phases = j::field(&state, "phases");
    let next_phases = j::arr();
    let mut pi: usize = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        let items = j::field(&ph, "items");
        let next_items = j::arr();
        let mut ii: usize = 0;
        while ii < items.len() {
            let it = j::item(&items, ii);
            let hit = (pi as i64) == t_pi && (ii as i64) == t_ii;
            if op == "start" {
                if hit { j::put(&it, "status", "in_progress"); }
                else if j::text(&it, "status") == "in_progress" { j::put(&it, "status", "pending"); }
                next_items.push(it);
            } else if op == "done" {
                if hit { j::put(&it, "status", "done"); }
                next_items.push(it);
            } else if op == "drop" || op == "rm" {
                if !hit { next_items.push(it); }
            } else if op == "block" {
                if hit {
                    j::put(&it, "status", "blocked");
                    if reason != "" { j::put(&it, "reason", reason.clone()); }
                }
                next_items.push(it);
            } else if op == "unblock" {
                if hit {
                    let clean = j::obj();
                    j::put(&clean, "content", j::text(&it, "content"));
                    j::put(&clean, "status", "pending");
                    next_items.push(clean);
                } else {
                    next_items.push(it);
                }
            } else {
                next_items.push(it);
            }
            ii = ii + 1;
        }
        ph.set("items", next_items);
        next_phases.push(ph);
        pi = pi + 1;
    }
    let out = j::obj();
    out.set("phases", next_phases);
    out
}

fn mutate_phase_at(state: &Json, t_pi: i64, op: String) -> Json {
    let phases = j::field(state, "phases");
    let next_phases = j::arr();
    let mut pi: usize = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        if (pi as i64) == t_pi {
            if op == "done" {
                let items = j::field(&ph, "items");
                let next_items = j::arr();
                let mut ii: usize = 0;
                while ii < items.len() {
                    let it = j::item(&items, ii);
                    j::put(&it, "status", "done");
                    next_items.push(it);
                    ii = ii + 1;
                }
                ph.set("items", next_items);
                next_phases.push(ph);
            }
            // drop / rm omits the phase
        } else {
            next_phases.push(ph);
        }
        pi = pi + 1;
    }
    let out = j::obj();
    out.set("phases", next_phases);
    out
}

fn apply_bulk_start(state: &Json, items_arg: Json) -> Json {
    let targets = j::arr();
    let mut i: usize = 0;
    while i < items_arg.len() {
        let task = j::item(&items_arg, i).as_str();
        let hit = find_item(state, task.clone());
        if j::field(&hit, "ambiguous").as_bool() { return err_res(format!("ambiguous task prefix: {}", task)); }
        if !j::field(&hit, "found").as_bool() { return err_res(format!("unknown task: {}", task)); }
        targets.push(hit);
        i = i + 1;
    }
    let phases = j::field(state, "phases");
    let next_phases = j::arr();
    let mut pi: usize = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        let items = j::field(&ph, "items");
        let next_items = j::arr();
        let mut ii: usize = 0;
        while ii < items.len() {
            let it = j::item(&items, ii);
            let mut is_target = false;
            let mut ti: usize = 0;
            while ti < targets.len() {
                let h = j::item(&targets, ti);
                if h.get("pi").as_i64() == (pi as i64) && h.get("ii").as_i64() == (ii as i64) { is_target = true; }
                ti = ti + 1;
            }
            if is_target { j::put(&it, "status", "in_progress"); }
            else if j::text(&it, "status") == "in_progress" { j::put(&it, "status", "pending"); }
            next_items.push(it);
            ii = ii + 1;
        }
        ph.set("items", next_items);
        next_phases.push(ph);
        pi = pi + 1;
    }
    let built = j::obj();
    built.set("phases", next_phases);
    let next = promote_next(built);
    ok_res(next.clone(), render(&next))
}

fn apply_bulk(state: &Json, op: String, items_arg: Json, reason: String) -> Json {
    if op == "start" { return apply_bulk_start(state, items_arg); }
    let mut cur = j::copy(state);
    let mut i: usize = 0;
    while i < items_arg.len() {
        let task = j::item(&items_arg, i).as_str();
        let cur_snap = j::copy(&cur);
        let hit = find_item(&cur_snap, task.clone());
        if j::field(&hit, "ambiguous").as_bool() { return err_res(format!("ambiguous task prefix: {}", task)); }
        if !j::field(&hit, "found").as_bool() { return err_res(format!("unknown task: {}", task)); }
        cur = mutate_item_at(cur, hit.get("pi").as_i64(), hit.get("ii").as_i64(), op.clone(), reason.clone());
        i = i + 1;
    }
    let next = promote_next(cur);
    ok_res(next.clone(), render(&next))
}

fn is_bulk_op(op: String) -> bool {
    op == "start" || op == "done" || op == "drop" || op == "block" || op == "unblock" || op == "rm"
}

fn check_selector(op_obj: &Json, key: String) -> Json {
    let out = j::obj();
    out.set("ok", j::flag(true));
    j::put(&out, "val", "");
    if !op_obj.has(key.clone()) || op_obj.get(key.clone()).is_null() { return out; }
    let v = op_obj.get(key.clone());
    if !v.is_str() {
        out.set("ok", j::flag(false));
        j::put(&out, "err", format!("{} must be a string", key));
        return out;
    }
    let s = v.as_str();
    if s.trim() != "" { j::put(&out, "val", s); }
    out
}

fn apply_single_task_or_phase(state: &Json, op: String, task: String, phase_name: String) -> Json {
    if task != "" && phase_name != "" {
        return err_res(format!("{} cannot combine task and phase", op));
    }
    if phase_name != "" {
        let pi = find_phase_idx(state, phase_name.clone());
        if pi < 0 { return err_res(format!("unknown phase: {}", phase_name)); }
        let next = promote_next(mutate_phase_at(&j::copy(state), pi, op));
        return ok_res(next.clone(), render(&next));
    }
    if task != "" {
        let hit = find_item(state, task.clone());
        if j::field(&hit, "ambiguous").as_bool() { return err_res(format!("ambiguous task prefix: {}", task)); }
        if j::field(&hit, "found").as_bool() {
            let next = promote_next(mutate_item_at(j::copy(state), hit.get("pi").as_i64(), hit.get("ii").as_i64(), op, ""));
            return ok_res(next.clone(), render(&next));
        }
        let pi = find_phase_idx(state, task.clone());
        if pi >= 0 {
            let next = promote_next(mutate_phase_at(&j::copy(state), pi, op));
            return ok_res(next.clone(), render(&next));
        }
        return err_res(format!("unknown task: {}", task));
    }
    err_res(format!("{} requires task or phase", op))
}

fn apply_append(state: &Json, phase_name: String, items_arg: Json) -> Json {
    let pi = find_phase_idx(state, phase_name.clone());
    if pi < 0 { return err_res(format!("unknown phase: {}", phase_name)); }
    if !items_arg.is_array() { return err_res("append requires items array"); }
    let phases = j::field(state, "phases");
    let next_phases = j::arr();
    let mut i: usize = 0;
    while i < phases.len() {
        let ph = j::item(&phases, i);
        if (i as i64) == pi {
            let items = j::field(&ph, "items");
            let mut k: usize = 0;
            while k < items_arg.len() {
                let raw = j::item(&items_arg, k);
                if !raw.is_str() || raw.as_str().trim() == "" {
                    return err_res("append items must be non-empty strings");
                }
                let it = j::obj();
                j::put(&it, "content", raw.as_str().trim());
                j::put(&it, "status", "pending");
                items.push(it);
                k = k + 1;
            }
            ph.set("items", items);
        }
        next_phases.push(ph);
        i = i + 1;
    }
    let built = j::obj();
    built.set("phases", next_phases);
    let next = promote_next(built);
    ok_res(next.clone(), render(&next))
}

fn validate_bulk_items(op: String, op_obj: &Json) -> String {
    let items = j::field(op_obj, "items");
    if !items.is_array() { return format!("{} items must be an array of task names", op); }
    let mut i: usize = 0;
    while i < items.len() {
        let it = j::item(&items, i);
        if !it.is_str() { return format!("{} items must be an array of task names", op); }
        if it.as_str().trim() == "" { return format!("{} items must be non-empty task names", op); }
        i = i + 1;
    }
    if op_obj.has("reason") && !op_obj.get("reason").is_null() && !op_obj.get("reason").is_str() {
        return "block reason must be a string";
    }
    ""
}

pub fn apply_op(state: &Json, op_obj: &Json) -> Json {
    let op = j::text(op_obj, "op");
    let t_sel = check_selector(op_obj, "task");
    if !t_sel.get("ok").as_bool() { return err_res(j::text(&t_sel, "err")); }
    let p_sel = check_selector(op_obj, "phase");
    if !p_sel.get("ok").as_bool() { return err_res(j::text(&p_sel, "err")); }
    let task = j::text(&t_sel, "val");
    let phase_name = j::text(&p_sel, "val");
    let reason = j::text(op_obj, "reason");

    if is_bulk_op(op.clone()) && op_obj.has("items") && !op_obj.get("items").is_null() {
        let berr = validate_bulk_items(op.clone(), op_obj);
        if berr != "" { return err_res(berr); }
        let items = j::field(op_obj, "items");
        if items.len() > 0 {
            if task != "" || phase_name != "" { return err_res(format!("{} cannot combine items with task or phase", op)); }
            return apply_bulk(state, op, items, reason);
        }
        if task == "" && phase_name == "" {
            return err_res(format!("{} requires a non-empty items list or a task/phase", op));
        }
    }

    if op == "view" {
        let copy = j::copy(state);
        return ok_res(copy.clone(), render(&copy));
    }
    if op == "init" {
        let list = j::field(op_obj, "list");
        return apply_init(state, list);
    }
    if op == "start" {
        if task == "" { return err_res("start requires a task"); }
        let hit = find_item(state, task.clone());
        if j::field(&hit, "ambiguous").as_bool() { return err_res(format!("ambiguous task prefix: {}", task)); }
        if !j::field(&hit, "found").as_bool() { return err_res(format!("unknown task: {}", task)); }
        let next = mutate_item_at(j::copy(state), hit.get("pi").as_i64(), hit.get("ii").as_i64(), "start", "");
        return ok_res(next.clone(), render(&next));
    }
    if op == "done" || op == "drop" || op == "rm" {
        return apply_single_task_or_phase(state, op, task, phase_name);
    }
    if op == "block" {
        if task == "" { return err_res("block requires a task"); }
        let hit = find_item(state, task.clone());
        if j::field(&hit, "ambiguous").as_bool() { return err_res(format!("ambiguous task prefix: {}", task)); }
        if !j::field(&hit, "found").as_bool() { return err_res(format!("unknown task: {}", task)); }
        let next = promote_next(mutate_item_at(j::copy(state), hit.get("pi").as_i64(), hit.get("ii").as_i64(), "block", reason));
        return ok_res(next.clone(), render(&next));
    }
    if op == "unblock" {
        if task == "" { return err_res("unblock requires a task"); }
        let hit = find_item(state, task.clone());
        if j::field(&hit, "ambiguous").as_bool() { return err_res(format!("ambiguous task prefix: {}", task)); }
        if !j::field(&hit, "found").as_bool() { return err_res(format!("unknown task: {}", task)); }
        let next = promote_next(mutate_item_at(j::copy(state), hit.get("pi").as_i64(), hit.get("ii").as_i64(), "unblock", ""));
        return ok_res(next.clone(), render(&next));
    }
    if op == "append" {
        let items = j::field(op_obj, "items");
        return apply_append(state, phase_name, items);
    }
    err_res("unsupported op")
}

/// Actionable lookup-miss hint.
pub fn enrich_error(msg: String, state: &Json) -> String {
    let is_phase = msg.starts_with("unknown phase:");
    let is_task = msg.starts_with("unknown task:") || msg.starts_with("ambiguous task prefix:");
    if !is_phase && !is_task { return msg; }
    let phases = j::field(state, "phases");
    let mut vals: Vec<String> = Vec::new();
    let mut pi: usize = 0;
    while pi < phases.len() {
        let ph = j::item(&phases, pi);
        if is_phase {
            vals.push(j::text(&ph, "name"));
        } else {
            let items = j::field(&ph, "items");
            let mut ii: usize = 0;
            while ii < items.len() {
                let c = j::text(&j::item(&items, ii), "content");
                let mut seen = false;
                let mut vi: usize = 0;
                while vi < vals.len() {
                    if vals[vi] == c { seen = true; break; }
                    vi = vi + 1;
                }
                if !seen { vals.push(c); }
                ii = ii + 1;
            }
        }
        pi = pi + 1;
    }
    if vals.len() == 0 { return msg; }
    let cap: usize = 12;
    let shown = if vals.len() > cap { cap } else { vals.len() };
    let mut joined = String::new();
    let mut k: usize = 0;
    while k < shown {
        if k > 0 { joined.push_str(", "); }
        joined.push_str(vals[k].clone());
        k = k + 1;
    }
    if vals.len() > cap { joined.push_str(format!(", … ({} total)", vals.len())); }
    let kind = if is_phase { "known phases" } else { "known tasks" };
    format!("{} — {}: {}", msg, kind, joined)
}

#[test]
fn core_state_machine_invariants() {
    let empty = j::parse_json("{\"phases\":[]}");
    let init_op = j::parse_json("{\"op\":\"init\",\"list\":[{\"phase\":\"Inspect\",\"items\":[\"read code\",\"review tests\"]},{\"phase\":\"Build\",\"items\":[\"ship\"]}]}");
    let r1 = apply_op(&empty, &init_op);
    assert!(r1.get("ok").as_bool());
    let s1 = j::field(&r1, "state");
    assert!(j::text(&r1, "output").contains("[>] read code"));
    assert!(j::text(&r1, "output").contains("Overall: 0/3 done."));

    let op_done = j::parse_json("{\"op\":\"done\",\"task\":\"revie\"}");
    let r2 = apply_op(&s1, &op_done);
    assert!(r2.get("ok").as_bool());
    let s2 = j::field(&r2, "state");
    assert!(j::text(&r2, "output").contains("Overall: 1/3 done."));

    let r_idem = apply_op(&s2, &init_op);
    assert!(j::text(&r_idem, "output").contains("Overall: 1/3 done."));

    let op_blk = j::parse_json("{\"op\":\"block\",\"task\":\"read code\",\"reason\":\"waiting on spec\"}");
    let r3 = apply_op(&s2, &op_blk);
    assert!(j::text(&r3, "output").contains("[!] read code — waiting on spec"));
    assert!(j::text(&r3, "output").contains("[>] ship"));
    let s3 = j::field(&r3, "state");
    let op_unblk = j::parse_json("{\"op\":\"unblock\",\"task\":\"read code\"}");
    let r4 = apply_op(&s3, &op_unblk);
    assert!(!j::text(&r4, "output").contains("waiting on spec"));

    let op_miss = j::parse_json("{\"op\":\"done\",\"task\":\"nope\"}");
    let r_miss = apply_op(&s2, &op_miss);
    assert!(!r_miss.get("ok").as_bool());
    let hint = enrich_error(j::text(&r_miss, "error"), &s2);
    assert!(hint.contains("known tasks: read code, review tests, ship"));
    assert_eq!(status_code("pending"), 0);
    assert_eq!(status_code("in_progress"), 1);
    assert_eq!(status_code("done"), 2);
    assert_eq!(status_code("blocked"), 3);
    assert_eq!(next_active_count(0, 1), 1);
    assert_eq!(progress_pct(1, 3), 33);
    assert_eq!(progress_pct(3, 3), 100);
}

fn run_op(state: &Json, op: String) -> Json { apply_op(state, &j::parse_json(op)) }

fn plan() -> Json {
    j::field(&run_op(&j::parse_json("{\"phases\":[]}"), "{\"op\":\"init\",\"list\":[{\"phase\":\"Setup\",\"items\":[\"install deps\",\"write config\"]},{\"phase\":\"Build\",\"items\":[\"implement core\",\"add tests\"]}]}"), "state")
}

fn after(state: &Json, op: String) -> Json {
    let r = run_op(state, op);
    assert!(r.get("ok").as_bool());
    j::field(&r, "state")
}

fn refused(state: &Json, op: String, why: String) {
    let before = j::dump(state);
    let r = run_op(state, op);
    assert!(!r.get("ok").as_bool());
    assert_eq!(j::text(&r, "error"), why);
    assert_eq!(j::dump(state), before);
}

#[test]
fn bulk_transitions_are_ordered_and_atomic() {
    let s = plan();
    let started = render(&after(&s, "{\"op\":\"start\",\"items\":[\"write config\",\"add tests\"]}"));
    assert!(started.contains("[ ] install deps"));
    assert!(started.contains("[>] write config"));
    assert!(started.contains("[>] add tests"));
    let done = render(&after(&s, "{\"op\":\"done\",\"items\":[\"install deps\",\"write config\"]}"));
    assert!(done.contains("[>] implement core"));
    assert!(done.contains("Overall: 2/4 done."));
    refused(&s, "{\"op\":\"done\",\"items\":[\"install deps\",\"nope\"]}", "unknown task: nope");
    refused(&s, "{\"op\":\"done\",\"items\":[\"install deps\",\"i\"]}", "ambiguous task prefix: i");
    refused(&s, "{\"op\":\"done\",\"items\":[\"Build\"]}", "unknown task: Build");
    refused(&s, "{\"op\":\"done\",\"items\":[\"install deps\"],\"task\":\"write config\"}", "done cannot combine items with task or phase");
    refused(&s, "{\"op\":\"done\",\"task\":\"install deps\",\"phase\":\"Setup\"}", "done cannot combine task and phase");
    let blocked = after(&s, "{\"op\":\"block\",\"items\":[\"implement core\",\"add tests\"],\"reason\":\"external\"}");
    assert!(render(&blocked).contains("[!] add tests — external"));
    let unblocked = render(&after(&blocked, "{\"op\":\"unblock\",\"items\":[\"implement core\",\"add tests\"]}"));
    assert!(!unblocked.contains("external"));
    let dropped = render(&after(&s, "{\"op\":\"drop\",\"items\":[\"install deps\",\"add tests\"]}"));
    assert!(dropped.contains("[>] write config"));
    assert!(!dropped.contains("install deps"));
}

#[test]
fn phase_and_single_operations() {
    let s = plan();
    assert!(render(&after(&s, "{\"op\":\"done\",\"phase\":\"Build\"}")).contains("2. Build (2/2)"));
    assert!(render(&after(&s, "{\"op\":\"done\",\"task\":\"install deps\",\"items\":[]}")).contains("[x] install deps"));
    assert!(render(&after(&s, "{\"op\":\"append\",\"phase\":\"Build\",\"items\":[\"review diff\"]}")).contains("[ ] review diff"));
    let moved = render(&after(&s, "{\"op\":\"start\",\"task\":\"add tests\"}"));
    assert!(moved.contains("[>] add tests") && moved.contains("[ ] install deps"));
    refused(&s, "{\"op\":\"init\",\"list\":[]}", "init requires a non-empty list of phases");
    assert!(render(&j::parse_json("{\"phases\":[]}")).contains("Todo list is empty."));
}
