# Plugin runtime

Read when changing `rust/crates/hilody_plugin_runtime/`, plugin FFI in
`rust/crates/hilody_bridge/`, or the Dart FFI boundary in
`lib/src/plugins/data/run/rust_plugin_engine.dart` and
`lib/src/plugins/data/native/rust_script_checker.dart`.
For the public JS contract see [plugin-host-api.md](plugin-host-api.md); for
the Dart runner, admission, fetch policy, and logs see [plugins.md](plugins.md);
for non-plugin Rust pools see [ARCHITECTURE.md](../ARCHITECTURE.md#rust-crates-and-thread-pools).

## Instance and threads

`hilody_plugin_runtime` is plain Rust with no FFI and no dependency on
`hilody_media`. `PluginRuntime::new(RuntimeConfig)` owns the normal JS pool,
the streaming JS pool, `JobRegistry`, and `LateDrain`. It keeps no process
globals except the opt-in panic hook (`install_quiet_panic_hook`), which
`hilody_bridge` installs at start (`init_app` in `src/api/native_info.rs`,
above its guarded-panic hook) and again on first runtime creation
(`runtime_holder.rs`). The bridge stores the single app instance in a
`OnceLock` sized from `pools::config::PLUGIN_*` and builds it lazily on first
plugin run or syntax check; `reset_plugin_runtime` and `cancel_plugin_job`
check `existing()` so startup never spawns plugin threads. Tests construct
their own instances.

Both worker pools start eagerly in `PluginRuntime::new`: a lazy stream pool
would race with `shutdown` (a thread started after the join pass would never be
joined). The cost is one idle streaming thread with an 8 MiB virtual stack
(committed only when touched).

| Thread | Count | Started by | Notes |
|---|---|---|---|
| `plugin-js-N` | 12 (`WORKER_THREADS`) | `PluginRuntime::new` | Normal JS workers, 8 MiB stack, queue of 16 (`QUEUE_CAPACITY`) |
| `plugin-js-stream-N` | 1 (`STREAM_WORKER_THREADS`) | `PluginRuntime::new` | Streaming JS worker, 8 MiB stack, queue 0 (`STREAM_QUEUE_CAPACITY`) |
| `plugin-js-check` | 1 per `check_script` | `check_script` call | Dedicated thread so syntax checks never wait for or take a worker; 8 MiB stack because parser recurses; call blocks until finished |
| `plugin-late-answers` | 1 | First abandoned host future | Drains abandoned host futures (`LateDrain`) |

Plugin threads are spawned by `hilody_plugin_runtime`, not by bridge rayon
pools. `RuntimeConfig::on_thread_start` (`ThreadStartHook`) runs first on every
thread with the thread name; a panicking hook is ignored. The bridge's
`thread_started` hook is currently a no-op so plugin threads keep normal
priority (user-facing latency). Any configured `stack_bytes` below
`THREAD_STACK_BYTES` (8 MiB) is raised to 8 MiB because QuickJS permits
`SCRIPT_STACK_BYTES` (1 MiB) of JS stack and native recursion (`JSON.parse`,
`String`) must hit QuickJS's limit before overflowing the OS stack.

`cacheStorage` spaces (`host/cache.rs`) are owned by the `PluginRuntime`
instance, in RAM only. The app names the space of a run in
`ScriptRequest::cache_key` (`domain/run/cache_key.dart`); `None` leaves
`cacheStorage` undefined, which only a package of the old form gets.

Lifecycle invariants:

- Every job creates a fresh QuickJS `Runtime` and `Context` on its worker,
  runs, and drops both on that worker. A panic inside a job maps to
  `ScriptStatus::Internal`; the worker survives.
- `reset()` sets every job's cancel flag and drains queued jobs as `Cancelled`;
  running workers stop within one cancel poll.
- `shutdown()` and `Drop` stop the pools and join threads with a 2 s bound
  (`SHUTDOWN_JOIN_BOUND`). A thread stuck in an uninterruptible native call
  (such as a huge `JSON.parse`) is left to exit on its own.

## `PluginHost`, park/waker, and stream-close rule

The runtime performs no I/O. `hilody_bridge` implements `PluginHost` via
`DartHost` (`rust/crates/hilody_bridge/src/host_dart.rs`) over per-run Dart
`fetch` and optional `stream` callbacks; `NoNetwork` fails every call with
`Network`.

`PluginHost::fetch` and `PluginHost::stream` return a boxed `Pending<T>` future
quickly; the JS worker polls it directly without an async runtime or bridge
pool thread. Every `FetchRequest` and `StreamCall` carries the run's
`install_id` so the host can enforce per-plugin state without exposing it to
JS.

**Park and waker.** While waiting for a host future, the JS worker polls it
with a thread-unparking `Waker` and parks with
`park_timeout(min(CANCEL_POLL, time_left))` (`CANCEL_POLL` = 50 ms). It wakes
on completion, every 50 ms to inspect the cancel flag, or at the deadline. A
host callback that panics (or throws across FRB) is caught quietly and reported
as `FetchOutcome::Network`.

**Stream-close contract (host side).** The host must keep one stream table per
run and close every stream still open when the run finishes or is cancelled.
During a run, Rust sends `PluginStreamOp::Close` when the script calls
`close()`, after a stream fails, or when an `Open` completes too late; Rust
does **not** send `Close` for streams still open at run end or on cancel (and a
cancel can stop a `Close` before it is sent). The host must immediately close
an `Open` that finishes after the run ended and tolerate a `Close` arriving
while that stream's `Open` is still pending.

## Cancel, deadline, and late-answers drain

Every job has a cancel flag and a wall-clock deadline (`DEFAULT_WALL_TIME` 15 s,
capped at `MAX_WALL_TIME` 90 s; streaming runs capped at `MAX_STREAM_WALL_TIME`
300 s). QuickJS's interrupt handler checks both, so `try/catch` in JS cannot
swallow a cancel or timeout. Blocked `fetch`, stream reads, and `sleep` check
both every 50 ms (`CANCEL_POLL`). A job cancelled while queued ends `Cancelled`
immediately and frees its slot.

The wall clock starts when a worker picks up the job, not while queued; callers
must keep an outer deadline covering queue wait. Dropping the caller's Rust
future also sets the cancel flag (`StopOnDrop`), though across FRB only
`cancel_plugin_job` cancels a running job.

Because Dart cannot abort an in-flight HTTP future, cancelling or timing out a
script leaves the Dart future running. The JS worker never drops a polled
abandoned future (its destructor could run on the wrong thread); instead it
hands the future to `LateDrain` (`rust/crates/hilody_plugin_runtime/src/host/late.rs`).
The single `plugin-late-answers` thread polls abandoned futures every 50 ms
until they finish and discards their results so the host releases resources.
Limits: at most `MAX_LATE` (256) futures at once, aged out after `MAX_LATE_AGE`
(120 s, above `MAX_WALL_TIME + MAX_OP_GRACE` and `MAX_STREAM_IDLE + MAX_OP_GRACE`).
Futures past the cap, past `MAX_LATE_AGE`, panicking, or still pending at drain
shutdown are `mem::forget`ten, never dropped.

## Rust API and result mapping

`PluginRuntime` exposes `begin_job`, `cancel_job`, `reset`, `check_script`,
`run`, `attach_job_events`, and `run_streaming`, mirrored in
`rust/crates/hilody_bridge/src/api/plugin_runtime.rs` and `plugin_stream.rs`
(with DTO conversions in `plugin_dto.rs`).

`PluginRuntime::run` and `run_streaming` always return a `ScriptResult` with
every field populated:

| Field | Meaning |
|---|---|
| `status` | `Ok`, `ScriptError`, `Timeout`, `Memory`, `Stack`, `Cancelled`, `OutputTooLarge`, `Internal`, `Busy` |
| `output_json` | `Response.success` JSON; empty unless `Ok` |
| `error_message`, `error_kind`, `retry_after_sec` | Non-`Ok` explanation; `ErrorKind` is `None`, `RateLimited`, `InvalidResponse`, `Server`, `Auth`, `Quota`, `Unavailable`, `Network`, `Unsupported`, `Restricted`, or `Live` (unknown kinds become `Server`) |
| `js_error` | Exception `{message, stack}` (`file:line:col`) for thrown/syntax errors, `Timeout`, `Memory`, `Stack`, and running-job cancel; absent for `Busy`, `Internal`, `OutputTooLarge`, `Response.error`, non-`Response` return, or missing `execute` |
| `logs` | Captured console lines up to 50 lines / 500 chars |
| `fetch_failure` | First failing `fetch` of the run, kept even if caught by JS (`TooManyRequestsError` maps to `InvalidRequest`) |
| `storage_json` | Full new `localStorage` JSON map only when modified and the run ended `Ok` or `ScriptError` |

Key status mapping rules:

- A script that throws, fails to compile, lacks `execute`, or returns anything
  other than a branded `Response.success` / `Response.error` ends
  `ScriptStatus::ScriptError` with `ErrorKind::InvalidResponse`.
- An empty `install_id`, invalid `input_json`, missing `entry` file, duplicate
  source filenames, a streaming run with `events: true` and no attached event
  sink, or a worker panic ends `ScriptStatus::Internal`.
- An unknown, already-used, or cancelled-before-start job id ends `Cancelled`.
  `begin_job` ids run at most once and remain registered until run, cancelled,
  or `reset`.
- `Busy` means all workers are occupied and the queue is full (nothing ran).
- `check_script(name, code)` compiles without executing and returns `None` or
  `ScriptProblem { message, line }` (1-based line; 0 when unknown).

## Security and engine invariants

- **QuickJS C `assert()`.** QuickJS is C code; a tripped `assert()` calls
  `abort()`, terminating the process (Rust `catch_unwind` cannot intercept it).
  Assertions remain enabled intentionally to fail closed instead of causing UB
  inside the user's library process. Heap/stack/output/time limits and the
  pinned `rquickjs` version are the mitigations.
- **Removed code compilation (`globals/no_eval.rs`).** Runs last in
  `globals::install` (test-only hooks install after it) for both normal and
  streaming runs via `engine::run_in_context`. Replaces `.constructor` on the
  four function prototypes (plain, async, generator, async generator) with a
  non-configurable throwing getter, deletes global `eval` and `Function`, and
  fails setup (`Internal`) if either remains. The prototype objects stay intact
  so the prelude's captured `Function.prototype.call` keeps working; `load()`
  and the entry script compile via Rust `eval_classic`.
- **Bounded `Html` (`src/host/html/`).** Six natives (`htmlParse`, `htmlSelect`,
  `htmlText`, `htmlHtml`, `htmlAttr`, `htmlTag`) run under `catch_unwind`
  (panic -> `Internal`) over a per-call `scraper` arena; JS holds opaque
  private-field handles. `CountingSink` (`sink.rs`) feeds html5ever in 1 KiB
  chunks (`PARSE_CHUNK_BYTES`), checks cancel/deadline between chunks, stops
  creating nodes past `MAX_HTML_NODES` (200 000) using a sentinel node (so
  formatting-element cloning cannot bypass the cap), charges element attributes
  (clones included) against `RUST_BYTE_BUDGET`, and aborts early past
  `MAX_HTML_DEPTH + EARLY_DEPTH_MARGIN` (512 + 64). `select.rs` implements its
  own `selectors::Element` wrapper (`Guarded`) that checks cancel/deadline
  every `CHECK_EVERY` (65 536) steps because `scraper::ElementRef::select` is
  uninterruptible. `serialize.rs` caps `html()`/`outerHtml()` at
  `MAX_SERIALIZED_BYTES` (4 MiB) while charging `RUST_BYTE_BUDGET`. Because
  `sink.rs` accesses html5ever internals, `html5ever`, `scraper`, `ego-tree`,
  `selectors`, and `cssparser` are pinned exactly in the workspace.
- **`unsafe` allowlist.** `hilody_plugin_runtime/Cargo.toml` sets
  `unsafe_code = "deny"` and permits `unsafe` only in `src/memory.rs` (capped
  QuickJS allocator) and `src/compile_check.rs` (raw compile-only check),
  enforced by `tool/check_rust`. See [code-standards.md](code-standards.md#rust).
- **Android and iOS bindgen.** `rquickjs-sys` ships no Android or iOS bindings;
  `hilody_plugin_runtime/Cargo.toml` enables `rquickjs/bindgen` under
  `cfg(any(target_os = "android", target_os = "ios"))`. Under Nix, vendored
  cargokit carries a local patch pointing `bindgen` at the NDK clang/sysroot
  (enforced by `tool/check_rust`; see [code-standards.md](code-standards.md#rust)).

## Dart FFI boundary

Only two Dart files import `lib/src/rust/api/plugin_runtime.dart`:

- `lib/src/plugins/data/run/rust_plugin_engine.dart` (`RustPluginEngine`, also
  the sole importer of `lib/src/rust/api/plugin_stream.dart`), called by
  `PluginRunner`.
- `lib/src/plugins/data/native/rust_script_checker.dart` (`RustScriptChecker`),
  used at install time for compile-only syntax validation.

Boundary invariants:

- **No second FRB init.** `lib/src/platform/data/native_library.dart`
  initialises `flutter_rust_bridge` once at startup. Neither `RustPluginEngine`
  nor `RustScriptChecker` calls `RustLib.init`.
- **Reset once per isolate.** `RustPluginEngine.reset()` guards
  `resetPluginRuntime()` behind a Dart static `_runtimeReset` so it runs once
  per process start and again after a hot restart (cancelling workers held by
  the dead isolate). Call only from the main isolate.
- **Streaming event gate.** `RustPluginEngine.runStreaming` attaches
  `StreamEventGate` (`lib/src/plugins/data/run/stream_event_gate.dart`) to the
  synchronous `pluginJobEvents` stream before starting `runPluginStreamScript`,
  delivers events in order, waits up to 2 s (`settle`) after the script result
  for the stream to close, and then cancels the subscription without awaiting
  cancel. Callback throws are logged by `runtimeType` only and never abort the
  run.

For admission (`RunAdmission` normal/urgent/stream), outer deadlines, fetch
judging (`HttpPluginFetchHandler`, `StreamFetchHandler`, `StreamTable`), and
run logging, see [plugins.md](plugins.md#run-pipeline).

## Tests and `compat_repo`

Integration tests in `rust/crates/hilody_plugin_runtime/tests/` share one
`PluginRuntime` per test binary behind a mutex (`tests/common/mod.rs`) and use
`FakeHost` to verify `install_id` propagation and requests.

- `tool/check_rust` runs `hilody_plugin_runtime` tests with `-- --test-threads=1`
  so wall-clock bounds in `tests/limits.rs` do not contend for CPU.
- `tests/html.rs`, `tests/html_memory.rs`, `tests/html_fuzz.rs` (bounded
  `proptest`, 64 cases per generator, ignored in debug), and the wall-clock
  tests in `host/html/sink_tests.rs` run in `--release` mode in
  `tool/check_rust` so shipped behaviour (debug assertions off) is verified.
- `tests/compat_repo.rs` checks every plugin in a local plugin repository
  against a fake host answering `200 {}`. It skips itself when
  `HILODY_PLUGIN_REPO` is unset (CI never sets it). Run locally against a local
  HTTP server (`127.0.0.1` or `localhost` only):

```bash
python3 -m http.server 8765 --bind 127.0.0.1
HILODY_PLUGIN_REPO=http://127.0.0.1:8765/plugins.json \
  cargo test -p hilody_plugin_runtime --test compat_repo -- --nocapture
```

It fails on `Internal`, `Stack`, `Memory`, or `Timeout`, missing host globals,
a failing `check_script`, or any request missing `install_id`.
