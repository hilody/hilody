# Code standards

The architectural rules are in [ARCHITECTURE.md](../ARCHITECTURE.md) and are
enforced by the gate. This file covers the rest.

## Naming

- Dart: `snake_case.dart` files, `UpperCamelCase` types, `lowerCamelCase`
  members.
- Rust: `snake_case.rs`, standard Rust naming.
- Settings keys: `<module>.<name>`, `<name>` in snake_case (see Settings below).
- Tests mirror the source path: `lib/src/extension/...` is tested in
  `test/extension/`.

## Dart

- Lints: `flutter_lints` plus `avoid_dynamic_calls` as error
  (`analysis_options.yaml`). Fix warnings instead of silencing them.
- The architecture rules cannot be silenced with `// ignore:`; the CLI gate
  rejects such comments.
- Import `package:material_ui/material_ui.dart`, not
  `package:flutter/material.dart`. Icons come from `KIcons`
  (`packages/kanaru_ui`), which is the only file that names `Icons`.
- Widgets and layout tokens come from `kanaru_ui` (`KSpace`, `KRadius`,
  `KShape`, `KLayout`, `KMotion`); no width-based switching outside
  `kanaru_ui` and `shell/`.
- Row tint edges: hosts (`showKSheet`, `showKDialog`, pickers, menus) provide
  `KRowEdgesScope` (`fullBleed` = square, full width in bottom sheets; `inset`
  = rounded, 8 dp from both edges elsewhere); `SelectionRow`, `KListRow`,
  `KMenuRow` read it. Call sites never pad or round a row tint. Cover options
  use `SelectionRow.media` (the library `KMediaCard` row).
- Icon buttons are `KIconButton` (`kanaru_ui`): the icon plus its own
  `padding` (default horizontal `KSpace.x2`), no disc and no 48 dp box.
  Material `IconButton` stays only for the filled and tonal variants
  (`IconButton.filled` / `.filledTonal` with a local style). Icon sizes come
  from `KIconSize` (xs 16, sm 20, md 24, lg 32, xl 40, hero 48), never a
  number; an icon that scales with a box derives its size from that box.
  `KPressable` (scale + ink) is for cards and rows; `KIconButton` (icon
  opacity) is for icons. Tests find a `KIconButton` by its widget, not with
  `find.byTooltip` (its tooltip is kept out of semantics).
- Text sizes come from the `Theme.of(context).textTheme` roles; no `fontSize:`
  literal anywhere. A weight is set at the site with `copyWith(fontWeight: ...)`.
- Review greps for the two rules above. Allowed hits: the `iconButtonTheme`
  in `kanaru_ui` `kanaru_theme.dart`; filled and tonal buttons
  (`IconButton.filled` / `.filledTonal` with a local style: the play and
  shuffle discs, the filled play button, the queue locate button, the open
  state of a panel or filter toggle); the 72 dp Now Playing play disc, which
  is a button size, not an icon size; the icon-size definitions in
  `KIconSize`. Anything else is a finding:

  ```bash
  git grep -nE "(^|[^A-Za-z_])IconButton(\.|\(|Theme)" -- lib packages/kanaru_ui/lib
  git grep -nE "\b(iconSize|size) *: *[0-9]+(\.[0-9]+)?\b" -- lib packages/kanaru_ui/lib
  git grep -nE "[A-Za-z]*[iI]con[A-Za-z]*Size *= *[0-9]" -- lib packages/kanaru_ui/lib
  git grep -nE "fontSize *: *[0-9]" -- lib packages/kanaru_ui/lib
  ```
- Spacing between siblings is `KGap(KSpace.xN)`, not a sized box. Choice lists
  use `SelectionRow` (text row: `KCheckMark` at the start; icon row: tint only, plain tick on the right when `multi` or `alikeOptions`) / `showSelectionPicker` (no radios); a choice needing
  confirmation goes through `confirm:`, never pop-then-ask. `kanaru_ui` has no
  music types; app covers wrap `KCover`.
- Long lists get fast scrolling from `KFastScroller` (`kanaru_ui`); no
  `Scrollbar(` / `RawScrollbar(` outside `packages/kanaru_ui`.
- Errors: expected failures are values (`Result`, sealed `Ok`/`Err` in
  `foundation/result.dart`); unexpected ones propagate and are logged with
  `package:logging`. No silent catches.
- Platform differences sit behind an interface in `platform/`.
- Keep files under about 200 lines; split along module boundaries.
- Serial async work (one task at a time, in call order) uses `SerialChain`
  (`foundation/async/serial_chain.dart`), never a hand-rolled `_tail.then`.
  Debug builds assert on any `run` on a chain from code running in the zone of
  one of that chain's tasks while that task is still running, awaited or not;
  callbacks that fire after their task ended are fine. Code that must call the
  chain from inside a task hops out through a zone captured outside every task
  (`_homeZone`). Not on it, by design: `MediaKitEngine._run`,
  `PluginWriteQueue`, `PluginRunLog._enqueue` (one queue per key) and
  `WaveformLoader._showing` (a gate, not a queue).
- Choice lists in UI are rows with the value on the left and a check mark on
  the right of the selected row, not radio buttons.

## Riverpod

- Every `.family` provider is `isAutoDispose: true`. Riverpod 3 keeps families
  alive otherwise.
- A widget watches the narrowest value it needs: `select` on a shared stream
  (`isCurrentTrackProvider(id)`, `isFavoriteProvider(id)`). Lists never watch a
  per-row stream and never watch `nowPlayingProvider` whole.
- Startup results are provider overrides (`runKanaru`). Tests override them the
  same way.

## Shared files and lanes

- Frozen (F) and seeded (S) files are listed in ARCHITECTURE.md. An F file is
  not edited by a lane; a contract change is a follow-up PR into `dev`.
- A seed body is replaced by its owner lane, which keeps the F declarations
  with the same names and types, and deletes every "not yet" stand-in.
- Each module registers from one file per concern (`*_registration.dart`), so
  lanes never share a file.
- Lanes add no dependency to `pubspec.yaml` or `packages/*/pubspec.yaml`, and no
  crate to `rust/Cargo.toml` without a follow-up PR first. The wave-1 set is
  already in place: `audio_service`, `audio_session`, `permission_handler`,
  `gap`, `unorm_dart` (pinned), and the Rust crates in `rust/Cargo.toml`
  (`lofty`, `image`, `symphonia`, `blake3`, `material-colors`, `whatlang`, ...).

## Use what exists

Before writing a helper, look here. `tool/check_reuse` (second step of
`tool/check`, plain bash over `git grep`, about a second) fails when code
re-implements one of these; its message names the rule and points back to this
section. `tool/check_reuse --list-rules` lists the rules.

- A hit is excused by a marker on its line or the line directly above:
  `// reuse-ok: <rule-id>: <reason>`. The reason is required and the reviewer
  checks it against the table. A marker that excuses nothing (the code moved or
  went away), names an unknown rule or has no reason fails the gate.
- A second public top-level function with the name of an existing one (rule
  `dup-top-level-name`) fails too: reuse the first, or mark every definition.
- A rule is added in the PR that removes the copies it guards: a row in
  `tool/check_reuse`, a canary file in
  `tool/architecture_lint/test/fixtures/reuse_canaries/` (one planted hit per
  rule; the self-test fails when a pattern stops matching it), and the markers
  for the legitimate survivors. A scenario double in `test/` that does more than
  the shared fake (an extra interface, scripted dialogs, call times) stays with
  `// reuse-ok: test-fake: <what it does more>` above its class.
  A test helper that must wait differently (real file I/O with no state to poll,
  a bounded microtask poll) keeps its name with
  `// reuse-ok: test-settle-def: <why the toolkit does not fit>`.
  A real sleep in a test (rule `test-real-sleep`) is a `Future.delayed(` /
  `Future<T>.delayed(` call with a `Duration(...)` of any unit or a first
  argument that starts with a lowercase letter or `_` (a variable, a field,
  `widget.delay`, an expression such as `_step * 3`), or a dart:io `sleep(`
  call; `Duration.zero` is an event-loop yield and does not count. A call that
  `dart format` splits over lines hits on its `.delayed(` line, even when the
  argument is `Duration.zero`: write a `Duration.zero` yield as a one-line call
  (or mark the split one). Prefer a wait
  on the result (`until`, `pumpUntil`, `settleIo`, a fake's `Completer`,
  `pumpEventQueue`). A sleep that must stay carries
  `// reuse-ok: test-real-sleep: <class>: <reason>` with a class of
  `negative-wait` (a negative check follows), `negative-past-interval` (outlasts
  an app constant, named in the reason), `clock-under-test`,
  `simulated-latency` (a delay inside a fake), `setup` (reaches a state before an
  action), `still-true` (something still holds after time passes) or `toolkit`
  (inside the wait helpers). The rule covers all of `test/`: a new sleep fails
  `tool/check_reuse` until it is converted or marked. A converted wait shows its
  condition false before the action that should make it true (an `expect`
  before the trigger, a value captured before, or a local break of the trigger
  that makes the wait time out). `settleIo` drains in-memory work only: real
  file, isolate, socket or stopwatch work waits on its result (`until`,
  `pumpUntil`).
  Patterns are POSIX ERE read by git: `\b`, `\s`, `\w` only outside
  brackets, `[[:alnum:]_]` inside.

| Need | Use | Where | Rule |
|---|---|---|---|
| Equality of lists, sets, maps | `collection` equalities in `domain/`, `listEquals` / `setEquals` / `mapEquals` elsewhere | Flutter foundation, `package:collection` | `list-equality` |
| Serial async queue | `SerialChain` (`run`, `whenIdle`, `whenSettled`, `close`, `onDrain`); fire and forget is `unawaited(chain.run(...))` | `foundation/async/serial_chain.dart` | `serial-chain` |
| Duration text | `formatClock(Duration, {roundUp})` | `foundation/format/duration_clock.dart` | `clock-text` |
| Time of day (always 24 h) | `timeOfDayText(DateTime)` | `foundation/format/time_of_day_text.dart` | `time-of-day` |
| Text folding | `foldDiacritics`, `asciiLower`; picker filtering through `MultiSelectionFilter` | `foundation/text/text_fold.dart`, `kanaru_ui` `multi_selection_model.dart` | `text-fold` |
| Path text (no file access) | `normalizeRootPath`, `isPathInside`, `folderKeyOf`, `fileExtensionOf`, `fileStemOf` | `foundation/path/posix_path.dart` | `path-helper` |
| Lyrics content hash | `lyricsContentHash` | `lyrics/domain/lyrics_content_hash.dart` | |
| AI built-in texts | `ai_builtin_texts.dart` | `ai/ui/ai_builtin_texts.dart` | |
| Library tab label | `libraryTabLabel` | `library/ui/browse/library_labels.dart` | |
| Can an online song's source play now (available, removed, locked), its plugin name | `remoteSourcesProvider` (`select` one `stateOf` answer); `RemoteSources.unknown` while loading (the first read starts it: a one-time caller reads at its own construction) | `plugins/state/remote_sources_provider.dart`, `media/domain/remote_sources.dart` | |
| mpv property read | `MpvPropertyRead` (`tryGet`, `tryInt`, `tryDouble`) | `playback/data/mpv_options.dart` | `mpv-property` |
| Read or write a setting with a fallback | `readSetting` / `writeSetting` | `platform/domain/setting.dart` | `settings-decode` |
| Is a track playable | `isPlayableTrack`, `PlayableQueue`; SQL `playableTrackWhere` | `media/domain/track_playable.dart`, `database/track_visibility.dart` | `playable-rule` |
| Add everything to Favorites | `favoriteAllRow` + `addAllToFavoritesAndSay` | `library/ui/menus/` | `favorites-all` |
| Start playback | `PlayRequests.begin()` then `playIds`; contract in `docs/system-architecture-library.md` | `library/state/play/play_requests.dart` | `play-start`, `play-request` |
| List filter and Back / Esc layer | `ListFilter`, `PageLayerScope` | `library/ui/browse/` | `page-layer` |
| Plugin run result to an error | `classifyFault` -> `RunFault`, then a per-feature switch | `plugins/domain/run/run_fault.dart` | `run-fault` |
| Confirm, destructive confirm | `confirmAction(destructive: ...)`, `KDestructiveButton` | `packages/kanaru_ui` `k_dialog.dart`, `k_destructive_button.dart` | `confirm-dialog`, `destructive-color` |
| Dialogs and sheets | `showKDialog`, `showKSheet` (root navigator by default) | `packages/kanaru_ui` | `raw-dialog`, `kui-raw-dialog`, `sheet-root`, `kui-scrim-45` |
| Plugin picture or glyph | `KImageTile` | `packages/kanaru_ui/lib/src/widgets/k_image_tile.dart` | `plugin-image` |
| Playlist name field | the field of `edit_playlist_fields.dart` | `library/ui/playlists/dialogs/` | `name-field-filter` |
| Plugin config checks, editor error line | `config_input_checks.dart`, `config_value_rules.dart`; `configFieldError` | `plugins/domain/config/`, `screens/plugins/config/config_texts.dart` | `config-bounds`, `config-field-error` |
| Close a modal once | `KModalCloseOnce` | `packages/kanaru_ui/lib/src/widgets/k_modal_close_once.dart` | `modal-close-once` |
| Audio permission blocked | `MediaPermissionState.audioBlocked` | `platform/domain/media_permissions.dart` | `audio-blocked` |
| Link to a plugin page | `pluginPageLocation(installId, {section})` | `plugins/domain/plugin_page_location.dart` | `plugin-page-location` |
| Is this page on top | `routerTopLocation` | `library/ui/router_top_location.dart` | `router-top-location` |
| Open settings at a section | `?section=` + `KReveal` | `packages/kanaru_ui` `setup/k_reveal.dart` | |
| Empty state, inline notice, detail title, settings section | `KEmpty`, `KInlineNotice`, `KDetailTitle`, `SetupSection` | `packages/kanaru_ui/lib/src/widgets/` | |
| Test double of `AppPaths` | `TestAppPaths.under(root)` (data, cache, config under `root`; `create: false` for a root that must not exist), `TestAppPaths.single(dir)` | `test/support/test_app_paths.dart` | `test-fake` |
| Test double of `LibraryScanCommands` | `FakeScanCommands` (`requests`, `rescans`, `failure`, `gate`) | `test/support/fake_scan_commands.dart` | `test-fake` |
| Test double of `DocumentPicker` | `FakeDocumentPicker` (strict: a member without a handler records in `unexpectedCalls`, throws, and fails the test at tear-down; `.inMemory()` for read / write / discard) | `test/support/fake_document_picker.dart` | `test-fake` |
| Test double of `FavoritesController` | `FakeFavorites(set:, toggle:)` / `.recording()` (strict like the picker; `failure`, `gate`) | `test/support/fake_favorites.dart` | `test-fake` |
| Test double of `PlaybackCommands` | `FakePlaybackCommands` | `test/support/fake_playback_commands.dart` | `test-fake` |
| Let async work finish in a widget test (in-memory drift streams / microtasks only) | `settleIo(t, rounds:, step:, andSettle:)`; never for file, isolate, socket or stopwatch work; anything read from real app paths (e.g. the full-app harness's temp folder) waits with `pumpUntil` on what the test checks | `test/support/async_settle.dart` | `test-settle-def` |
| Wait for a visible / provider state in a widget test | `pumpUntil(t, done, what:)` real-work mode (moves no fake time; real `timeout`); `step:` + `maxFake:` only for work on the fake clock | `test/support/async_settle.dart` | `test-settle-def` |
| Wait for a condition in a pure Dart test (real I/O, isolates, timers) | `until(done, what:, timeout:)`; inside `testWidgets` pass `tester:` | `test/support/async_settle.dart` | `test-settle-def` |
| Flush microtasks only | `pumpEventQueue(times: N)` (no helper) | `flutter_test` | |
| Test settings store and database | `MemorySettingsStore`, `openTestDb()` | `test/support/`, `test/database/support/test_db.dart` | |

## Generated code

Never edit: `*.g.dart`, `*.drift.dart`, `lib/src/rust/`, `lib/l10n/gen/`,
`frb_generated.rs`. They are committed so a clean checkout analyzes. Regenerate
with the commands in the README (drift: `build_runner`; Rust bridge:
`flutter_rust_bridge_codegen generate`; l10n: see Strings) and commit the result.

## Strings

All user-visible text goes through the part files
`lib/l10n/parts/<part>_<locale>.arb`. `en` is the template, `vi` must have the
same keys.

| Part | Key prefix | Owner |
|---|---|---|
| `app` | every key without another part's prefix | foundation |
| `scan` | `scan…` | scanner lane |
| `playback` | `playback…` | playback lane |
| `library` | `library…` | library UI lane |
| `online` | `online…` | online lane (other parts: see `arbParts` in `tool/merge_arb.dart`) |

Workflow:

1. Add the key to `en` and `vi` of your part.
2. `dart run tool/merge_arb.dart` (writes `lib/l10n/app_<locale>.arb`).
3. `flutter gen-l10n` (writes `lib/l10n/gen/`).

`tool/check` (its `static` part) runs `merge_arb --check` and `flutter gen-l10n`, so a stale merge
fails the gate. The merge fails on a duplicate key, a key outside its part's
prefix, a key missing in one locale, or an unknown part file.

`lib/l10n/app_*.arb` and `lib/l10n/gen/` are generated: never edit them. On a
rebase conflict, take either side and run the two commands again.

## Times of day

- Times of day: `timeOfDayText` (`foundation/format`), always 24 h, never the device 12 / 24 h setting.

## Settings

- One store: `SettingsStore` (`settings.json` in `configDir`). Do not add a second
  store (no `shared_preferences`, no table for settings).
- Declare each key once as a top-level `Setting<T>` in the owning module, with a
  default and JSON `decode` / `encode`. Declare one top-level provider per key
  (`final xProvider = settingNotifierProvider(xSetting);` or a `SettingNotifier`
  subclass). `settingNotifierProvider` builds a new provider on each call: never
  call it inside a widget or provider body.
- Name it `<module>.<name>` (`app` is the prefix for global appearance keys). A value a decoder does not understand falls back to
  the default and is logged; a store is never a reason to crash.
- Write through the notifier's `set`, which updates state at once. Outside a
  notifier read with `readSetting(store, setting)` and write with
  `writeSetting(store, setting, value)` (platform/domain/setting.dart). Nothing
  reads the file directly.
- A setting that must survive a crash mid-action is flushed by a flush hook
  (ARCHITECTURE.md, Flush and exit).

## Database

- DB errors from the file database arrive as `DriftRemoteException`. For a SQLite error, `remoteCause` is the `SqliteException` itself (one level): unwrap it in one helper in `lib/src/database/`, never `on SqliteException` in `lib/`. Errors from `beforeOpen` and the schema guard are nested; rely only on their `toString()`.
- Tables in `lib/src/database/tables/<module>_<group>_tables.dart`; SQL-only
  objects (FTS5 tables, triggers, seed rows) in a sibling `.drift` file.
- `schemaVersion` stays 1 until the first release. Change the tables in place;
  the debug schema guard asks to delete the developer database when the file
  differs. From the first release on, bump it and add a migration step.
- Every foreign key into `tracks` is `ON DELETE RESTRICT`, written explicitly
  (never the default `NO ACTION`). Owned child rows (`track_details`,
  `play_stats`, `track_artists`, `track_composers`, `track_album_artists`, `track_genres`) are deleted by the track GC; nothing references
  an owned child.
- Never `INSERT OR REPLACE` on `tracks` or `play_log`; use `ON CONFLICT`
  (`upsertTrackSnapshot`, `insertOrRevive`).
- Library reads filter with `visibleTrackWhere` / `isVisibleTrack`.
- Build every FTS `MATCH` input with `ftsPrefixQuery`, never by hand.
- Derived columns have one writer function (the stored-column rule in
  [system-architecture-library.md](./system-architecture-library.md#stored-column-rule)).
- Chunk `IN (...)` lists and multi-row inserts at 500 ids or rows.
- An online track and the row that references it are written in one
  transaction.
- Extensions never add indexes or triggers to public tables; they migrate their
  own tables by hand through `extension_schema`.
- Update `docs/system-architecture-database.md` with every schema change; a
  test checks that each table, index and trigger is named there.

## Covers and files

- Cover images live under `cacheDir/covers/` only. The database stores the
  cover key, never a path. Build paths with `coverRelativePath`; never join a
  key by hand.
- A file path from the database is validated (`isCoverKey`) before use.

## Rust

- `unsafe` only in `kanaru_bridge/src/os.rs` (thread priority) and, in
  `kanaru_plugin_runtime`, in `src/memory.rs` (the QuickJS allocator) and
  `src/compile_check.rs` (the compile-only check on the raw engine). The runtime
  crate sets `unsafe_code = "deny"` and `clippy::undocumented_unsafe_blocks`
  and allows `unsafe` with `#![allow(unsafe_code)]` in those two files only;
  every `unsafe` block carries a `// SAFETY:` comment. The Rust gate
  (`tool/check_rust`, also run by `tool/check --rust` and by the CI Rust job)
  first checks the cargokit patch marker (below), then greps for `unsafe`
  outside these three files (the whitelist patterns are anchored to the start of
  the path, so a line that merely mentions a whitelisted path is still
  reported), then runs `cargo fmt --check`, `cargo audit`, `cargo deny check licenses bans sources`
  (`rust/deny.toml`: eight allowed licenses and no copyleft, no new duplicate crate
  version beyond the explicit `skip` list, crates.io only), `cargo test` (the
  `kanaru_plugin_runtime` tests on one test thread, so its wall-clock bounds do
  not compete for the CPU) and `cargo clippy -D warnings`. CI installs the Rust
  toolchain with `dtolnay/rust-toolchain` pinned by commit SHA at the version of the
  flake's Rust (`nix develop -c rustc --version`): bump both together, and the
  cargo cache key carries that version. The plugin compat test needs `HILODY_PLUGIN_REPO`
  and skips itself without it; the gate and CI never set it.
- `kanaru_media` and `kanaru_plugin_runtime` have no FFI and do not depend on
  each other; only `kanaru_bridge` knows flutter_rust_bridge. Explicit DTOs,
  no `#[frb(mirror)]`.
- Every file is parsed under `guarded` (panic becomes `NativeError`), so
  never set `panic = "abort"`. Work runs on the pools in `pools.rs`, not on
  ad-hoc threads, except lyrics reads: each runs on its own thread per call,
  because a kernel-blocked read cannot be cancelled and a pool would let one
  dead mount block every later read (the caller times out and the stuck
  thread is left behind; once 2 such threads are stuck, a read starting then
  returns a transient `Timeout` until one ends; the cap is checked at start,
  so concurrent reads can exceed it, and callers should read one at a time).
  Record a pass result only on success or a permanent error kind; for a
  transient one (`NativeError.transient`: busy or dropped mounts, `Timeout`,
  `Cancelled`) leave the pass version alone. `Panic` is permanent.
- `kanaru_plugin_runtime` has no process globals: threads, the job registry
  and the late-answers drain belong to a `PluginRuntime` instance (`reset`
  cancels every job, `shutdown` and `Drop` join the threads). The bridge holds
  the one instance of the app; tests make their own. The only global is the
  opt-in panic hook of `install_quiet_panic_hook`. The bridge's `init_app` (once
  per process, a hot restart does not re-run it) chains two hooks: the quiet one
  above, and `guard::install_hook` below it, which writes one line (message and
  location, no backtrace) for a panic inside `guarded` and skips frb's capture and
  std's print. The Android logger is set to Warn, not frb's Trace.
- Second thread-per-call exception, next to the lyrics one: the compile-only
  check of a plugin script (`check_script`) runs on its own 8 MiB thread
  (`plugin-js-check`), because it is not a job of the worker pool and must
  not wait for or take a worker.
- Third-party versions are pinned in `rust/Cargo.toml` with the reason beside
  each. Pin exactly, unless the comment there says why not.
- Vendored cargokit local patch (`rust_builder/cargokit/`, otherwise upstream
  code). `build_tool/lib/src/android_environment.dart` `buildEnvironment()` sets
  `CLANG_PATH` (the NDK `clang`), and `LIBCLANG_PATH` to the NDK's libclang
  (`<prebuilt>/lib`, `<prebuilt>/bin` on Windows) when the environment does not
  set it already, so Android builds outside the Nix dev shell (Android Studio,
  a contributor's machine, the Pro build) need no setup; the Nix shell's own
  `LIBCLANG_PATH` wins when present. `--sysroot`/`--target` via
  `BINDGEN_EXTRA_CLANG_ARGS_<target>` were tested unnecessary: the generated
  bindings are byte-identical on arm64-v8a, armeabi-v7a and x86_64 without them,
  because the NDK clang finds its sysroot and bindgen passes the target. That holds
  only on a host without `/usr/include` (NixOS): elsewhere set
  `BINDGEN_EXTRA_CLANG_ARGS=--sysroot=<NDK sysroot>`, as `build.yml` does. Why:
  `rquickjs-sys` ships no Android bindings, so
  `bindgen` runs when building for Android, and the Nix dev shell's clang
  wrapper injects host glibc include dirs into it (`gnu/stubs-32.h` errors); the
  NDK clang with its sysroot avoids that. The lines sit between the marker
  comments `// kanaru-local-patch: android bindgen env (see docs/code-standards.md)`
  and `// kanaru-local-patch end`; the Rust gate `tool/check_rust` fails when
  `android_environment.dart` lacks the first marker comment, the `'CLANG_PATH'`
  or the `'LIBCLANG_PATH'` entry. A re-vendor of cargokit must re-apply the patch.
- iOS compiles on CI only (`.github/workflows/ios.yml`): push the commit to `ci-build/ios`.
  It also runs on `dev` when `ios/`, `rust/`, `lib/src/platform/` or the pubspecs change.
  Plugins come through Swift Package Manager; only `rust_lib_kanaru` and libmpv are pods.
  Flutter and CocoaPods edit `ios/` on macOS: a job that fails on "the build changed ios/"
  uploads the edits as `ios-patch`; `git apply` and commit them.
- Library code does not `unwrap` (lint); tests may.
- `cargo clippy --all-targets -- -D warnings` must pass.

## Tests

- New logic comes with tests for the main path and the failure cases.
- `tool/check_reuse` has its own self-test (`tool/architecture_lint/test/check_reuse_test.dart`): a rule without a canary file, or a pattern that no longer matches it, fails `tool/check`.
- `tool/check_names` (in `tool/check static`) keeps the old app name out after the rename to Hilody: the old GitHub org and the old platform id fail anywhere in the tree, the old product name as a whole word fails in `lib/`, `AndroidManifest.xml`, `linux/runner/`, `packaging/`, `README.md`, `LICENSE` and the plugin-runtime message file `rust/crates/kanaru_plugin_runtime/src/globals/no_eval.rs`, and in any case (`kanaru`, `KANARU`) in the platform files `linux/runner/`, `linux/CMakeLists.txt`, `packaging/linux/`, `AndroidManifest.xml` and `android/app/build.gradle.kts`. Internal names (`package:kanaru`, `kanaru_ui`, crates, `Kanaru*` classes, protocol ids) never match. History files are listed in its `HISTORY`. Self-test: `tool/architecture_lint/test/check_names_test.dart`.
- Run the narrowest tests while working, `tool/check --rust` before a PR.
- Repeat / flake-proof runs go to CI, never to local loops: add the label `repeat-tests` to the PR. It repeats the PR's changed `test/**/*_test.dart` files (default 20 runs over 4 runners, rounded up to a multiple of 4; `packages/kanaru_ui` tests are not covered); `.github/repeat-tests.txt`, read only when the PR changes it, adds files (e.g. users of a changed test support file) and sets `runs: <1..50>` (`tool/repeat_tests.sh`, `.github/workflows/repeat-tests.yml`).
- Tests of a seed check the real provider type, and a seed is not shipped:
  its owner lane deletes it and tests the real body.
- With `material_ui`, `find.byTooltip` does not match its `Tooltip`; use a
  local finder as in `test/shell/shell_test.dart`.

Real-app tests (`integration_test/`, run on Linux and the phone): see [integration-tests.md](integration-tests.md).

## App builds on CI

`.github/workflows/build.yml` builds the release app of any commit that contains it. Force push the commit to the branch of the platform; nothing else starts a build:

```bash
git push --force origin <commit>:refs/heads/ci-build/android   # or android-all, linux
```

| Branch | Artifact (kept 3 days) | Content |
|---|---|---|
| `ci-build/android` | `hilody-android-<sha>` | `app-release.apk` (arm64-v8a), `build-info.txt` |
| `ci-build/android-all` | `hilody-android-all-<sha>` | `app-release.apk` (every release ABI), `build-info.txt` |
| `ci-build/linux` | `hilody-linux-<sha>` | `bundle.tar.gz` (`bundle/hilody`), `build-info.txt` |

- The APK is signed with the shared debug key (secret `ANDROID_DEBUG_KEYSTORE_B64`), so `adb install -r` updates an installed test build. The job fails when the certificate is another one.
- The Linux bundle is built on Ubuntu 24.04 and links to system libraries (GTK 3, libsecret; libmpv is loaded at run time). On NixOS it needs nix-ld and the libraries of the dev shell (`nix develop`).
- The Rust version in `build.yml` is the one of `ci.yml` and the flake: bump them together.
- After a Flutter bump every `ci-build/*` branch saves its own copy of the SDK cache (about 1.6 GB) until `main` has one. Check `gh cache list` then: past 10 GB GitHub evicts old entries, the PR checks' included.

### Release signing

Release builds use the debug key unless `HILODY_KEY_PROPERTIES` holds the absolute path of a properties file with `storeFile` (absolute), `storePassword`, `keyAlias` and `keyPassword`. A path or file that is wrong stops the build.

- The file and the keystore stay outside the repository, and the variable is set only for the one command that makes a distributed build, never in a shell profile or on CI.
- An APK signed with the release key does not install over a debug-signed one, and the other way round: the installed app has to be uninstalled first, which deletes its data.

## Commits

Conventional commits (`feat:`, `fix:`, `refactor:`, `test:`, `docs:`, `ci:`),
focused, no secrets.
