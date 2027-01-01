//! `cacheStorage`: kept between calls per space, bounded, absent without a key.

// Helpers outside `#[test]` functions may unwrap too.
#![allow(clippy::unwrap_used)]

mod common;

use common::{block_on, file, request_with, rt};
use hilody_plugin_runtime::{ScriptResult, ScriptStatus as S};

/// Runs `body` as the function body of `execute` on the space `key`.
fn run(key: Option<&str>, body: &str) -> ScriptResult {
    let code = format!("function execute() {{ {body} }}");
    let mut request = request_with(rt::begin_job(), vec![file("search.js", &code)], "{}", 0);
    request.cache_key = key.map(str::to_owned);
    block_on(rt::run(request))
}

/// The JSON a successful `body` returned.
fn value(key: &str, body: &str) -> String {
    let r = run(Some(key), body);
    assert_eq!(r.status, S::Ok, "{r:?}");
    r.output_json
}

/// Which of `keys` the space still holds.
fn held(space: &str, keys: &[&str]) -> String {
    let list = keys.join("','");
    value(
        space,
        &format!(
            "return Response.success(['{list}'].filter(function (k) {{
               return cacheStorage.getItem(k) !== null; }}));"
        ),
    )
}

#[test]
fn a_value_is_read_by_the_next_call_of_the_same_space_only() {
    let _t = common::test();
    value(
        "same",
        "cacheStorage.setItem('a', '1'); return Response.success(null);",
    );
    let read = "return Response.success(cacheStorage.getItem('a'));";
    assert_eq!(value("same", read), r#""1""#);
    assert_eq!(value("other", read), "null");
    assert_eq!(value("", read), "null");
}

#[test]
fn an_empty_key_is_a_space_of_one_call() {
    let _t = common::test();
    let write = "cacheStorage.setItem('a', '1');
                 return Response.success(cacheStorage.getItem('a'));";
    assert_eq!(value("", write), r#""1""#);
    assert_eq!(
        value("", "return Response.success(cacheStorage.getItem('a'));"),
        "null"
    );
}

#[test]
fn remove_and_clear_forget_entries() {
    let _t = common::test();
    value(
        "removal",
        "cacheStorage.setItem('a', '1'); cacheStorage.setItem('b', '2');
         cacheStorage.setItem('c', '3'); cacheStorage.removeItem('a');
         return Response.success(null);",
    );
    assert_eq!(held("removal", &["a", "b", "c"]), r#"["b","c"]"#);
    value(
        "removal",
        "cacheStorage.clear(); return Response.success(null);",
    );
    assert_eq!(held("removal", &["a", "b", "c"]), "[]");
}

#[test]
fn a_full_space_drops_its_oldest_writes_without_an_error() {
    let _t = common::test();
    // Three entries of about 400 KiB do not fit in 1 MiB. `a` is written again,
    // so `b` is the oldest write.
    value(
        "full",
        "var big = 'x'.repeat(400 * 1024);
         cacheStorage.setItem('a', big); cacheStorage.setItem('b', big);
         cacheStorage.setItem('a', big); cacheStorage.setItem('c', big);
         return Response.success(null);",
    );
    assert_eq!(held("full", &["a", "b", "c"]), r#"["a","c"]"#);
}

#[test]
fn only_one_entry_over_the_quota_throws() {
    let _t = common::test();
    let caught = value(
        "quota",
        "cacheStorage.setItem('k', 'x'.repeat(1024 * 1024 - 1));
         try { cacheStorage.setItem('l', 'x'.repeat(1024 * 1024)); }
         catch (e) { return Response.success(e.name); }
         return Response.success('stored');",
    );
    assert_eq!(caught, r#""QuotaExceededError""#);
    assert_eq!(held("quota", &["k", "l"]), r#"["k"]"#);
}

#[test]
fn a_space_holds_at_most_4096_entries() {
    let _t = common::test();
    value(
        "many",
        "for (var i = 0; i <= 4096; i++) cacheStorage.setItem('k' + i, '');
         return Response.success(null);",
    );
    assert_eq!(held("many", &["k0", "k1", "k4096"]), r#"["k1","k4096"]"#);
}

#[test]
fn past_16_mib_the_space_unused_the_longest_goes() {
    let _t = common::test();
    let fill = "cacheStorage.setItem('k', 'x'.repeat(1024 * 1024 - 1));
                return Response.success(null);";
    for n in 0..16 {
        value(&format!("total-{n}"), fill);
    }
    // A read counts as use: `total-1` is now the one unused the longest.
    assert_eq!(held("total-0", &["k"]), r#"["k"]"#);
    value("total-16", fill);
    assert_eq!(held("total-1", &["k"]), "[]");
    assert_eq!(held("total-0", &["k"]), r#"["k"]"#);
    assert_eq!(held("total-16", &["k"]), r#"["k"]"#);
}

#[test]
fn overlapping_calls_keep_both_writes() {
    let _t = common::test();
    // Each call writes, waits for the other's write, then reads it.
    let body = |own: &str, other: &str| {
        format!(
            "cacheStorage.setItem('{own}', '1');
             while (cacheStorage.getItem('{other}') === null) sleep(10);
             return Response.success(null);"
        )
    };
    let first = body("a", "b");
    let first = std::thread::spawn(move || run(Some("overlap"), &first));
    let second = run(Some("overlap"), &body("b", "a"));
    assert_eq!(second.status, S::Ok, "{second:?}");
    assert_eq!(first.join().unwrap().status, S::Ok);
    assert_eq!(held("overlap", &["a", "b"]), r#"["a","b"]"#);
}

#[test]
fn a_write_survives_a_call_that_times_out() {
    let _t = common::test();
    let code = "function execute() { cacheStorage.setItem('a', '1'); while (true) {} }";
    let mut request = request_with(rt::begin_job(), vec![file("search.js", code)], "{}", 200);
    request.cache_key = Some("late".to_owned());
    assert_eq!(block_on(rt::run(request)).status, S::Timeout);
    assert_eq!(held("late", &["a"]), r#"["a"]"#);
}

#[test]
fn without_a_key_there_is_no_cache_storage() {
    let _t = common::test();
    let r = run(None, "return Response.success(typeof cacheStorage);");
    assert_eq!(r.output_json, r#""undefined""#, "{r:?}");
}
