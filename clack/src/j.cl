pub fn version() -> String { "1.1.0" }
pub fn obj() -> Json { std::Json::object() }
pub fn arr() -> Json { std::Json::array() }
pub fn strval(s: String) -> Json { std::Json::str(s) }
pub fn num(n: i64) -> Json { std::Json::int(n) }
pub fn flag(b: bool) -> Json { std::Json::bool(b) }
pub fn put(o: &Json, k: String, v: String) { o.set(k, strval(v)); }

pub fn text(o: &Json, k: String) -> String {
    if !o.is_object() || !o.has(k.clone()) { return ""; }
    let v = o.get(k);
    if v.is_str() { return v.as_str(); }
    ""
}

pub fn field(o: &Json, k: String) -> Json {
    if !o.is_object() || !o.has(k.clone()) { return obj(); }
    o.get(k)
}

pub fn item(a: &Json, i: usize) -> Json {
    if !a.is_array() || i >= a.len() { return obj(); }
    a.at(i)
}

pub fn dump(v: &Json) -> String { std::json::stringify(v.clone()) }

pub fn env(k: String) -> String {
    match std::env::var(k) { Some(v) => v, None => "" }
}

pub fn copy(v: &Json) -> Json {
    let r = std::json::parse(dump(v)); if r.is_ok() { return r.unwrap(); } obj()
}

pub fn parse_json(s: String) -> Json { std::json::parse(s).unwrap() }

pub fn int(o: &Json, k: String) -> i64 {
    if !o.is_object() || !o.has(k.clone()) { return 0; }
    let v = o.get(k);
    if v.is_int() { v.as_i64() } else { 0 }
}

pub fn truth(o: &Json, k: String) -> bool {
    if !o.is_object() || !o.has(k.clone()) { return false; }
    let v = o.get(k);
    v.is_bool() && v.as_bool()
}
