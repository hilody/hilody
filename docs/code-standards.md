# Code standards

Read this file when writing or reviewing Dart or Rust code in this repository.
Module DAG and layer rules live in [ARCHITECTURE.md](../ARCHITECTURE.md);
design-system widgets and UX rules live in [docs/design-system.md](design-system.md);
CI jobs and release builds live in [docs/ci-and-builds.md](ci-and-builds.md).

## Naming

- Dart: snake_case `.dart` files, UpperCamelCase types, lowerCamelCase
  members.
- Rust: snake_case `.rs` files, standard Rust conventions.
- Settings keys: `<module>.<name>`, `<name>` in snake_case (`app.*` for global
  appearance and display).
- Tests mirror source paths: `lib/src/extension/...` is tested under
  `test/extension/`.
- Never use the former app name in any tracked path, symbol, comment, or
  fixture (`tool/check_names` rejects it case-insensitively).

## Dart and UI rules

- **Lints:** `flutter_lints` plus `avoid_dynamic_calls: error`
  (`analysis_options.yaml`). Fix warnings instead of silencing them.
  Architecture rules cannot be suppressed with `// ignore:`;
  `tool/check_architecture.dart` rejects those comments.
- **Imports and icons:** import `package:material_ui/material_ui.dart`, never
  `package:flutter/material.dart`. Icons come from `KIcons`
  (`packages/hilody_ui/lib/src/icons/k_icons.dart`), the only file naming raw
  icon sets.
- **Use `hilody_ui` instead of raw Material controls:** outside
  `packages/hilody_ui`, do not use `Switch(`, `Checkbox(`, `Radio(`,
  `FilterChip(`, `ChoiceChip(`, `SegmentedButton(`, `ListTile(`,
  `RadioListTile(`, `Scrollbar(`, `RawScrollbar(`, raw
  `showDialog`/`showModalBottomSheet`/`showGeneralDialog`, or
  `Icon(KIcons.check)` as a choice mark. Use the `hilody_ui` equivalents
  ([docs/design-system.md](design-system.md)).
- **Call sites express intent, widgets own layout:** pass semantic parameters
  (`multi`, `selected`, `partial`, `destructive`, `enabled`, `fallback`,
  `onChanged: null` = locked) instead of appearance flags ("showCheck",
  "checkOnLeft", `tint`, `iconColor`). Layout decisions (check placement, tint
  edges via `KRowEdgesScope`, dense row metrics) stay inside `hilody_ui`.
- **Tokens and motion:** use `KSpace`, `KGap`, `KRadius`, `KShape`, `KLayout`,
  `KIconSize`, `KMotion`, and `KSpring`. Spacing between siblings is
  `KGap(KSpace.xN)`, not a sized box. `hilody_ui` has no music types: app
  covers wrap `KCover`. Widgets honour
  `MediaQuery.disableAnimationsOf` internally; screens never branch on it. No
  width-based layout switching outside `packages/hilody_ui` and
  `lib/src/shell/`.
- **Icon buttons and typography:** use `KIconButton` for plain icon buttons
  (icon + padding, no 48 dp box); reserve Material `IconButton.filled` /
  `.filledTonal` (with a local style) for filled or tonal discs, and
  `.outlined` (hairline `outlineVariant` border, `KRadius.sm`) for the
  icon-only main action in the head of a sheet or dialog. Icon sizes
  come from `KIconSize` (or derive from their container), never numeric
  literals. Text sizes come from `Theme.of(context).textTheme` roles; never
  write a `fontSize:` literal (set weight with `copyWith(fontWeight: ...)`).
- **Review greps** for icon buttons, icon sizes, and font sizes (allowed hits:
  `iconButtonTheme` in `hilody_theme.dart`, filled/tonal `IconButton` variants,
  the `.outlined` head action,
  the 72 dp Now Playing play disc button size, and `KIconSize` definitions):

  ```bash
  git grep -nE "(^|[^A-Za-z_])IconButton(\.|\(|Theme)" -- lib packages/hilody_ui/lib
  git grep -nE "\b(iconSize|size) *: *[0-9]+(\.[0-9]+)?\b" -- lib packages/hilody_ui/lib
  git grep -nE "[A-Za-z]*[iI]con[A-Za-z]*Size *= *[0-9]" -- lib packages/hilody_ui/lib
  git grep -nE "fontSize *: *[0-9]" -- lib packages/hilody_ui/lib
  ```

- **Errors and logging:** model expected failures as values (`Result` / `Ok` /
  `Err` in `hilody-cloud/packages/hilody_source_api/lib/src/result.dart`). Let unexpected errors propagate
  and log failures through `package:logging` (`Logger`), not `dart:developer`.
  Never write silent catch blocks; never log user URLs, credentials, or
  Bluetooth/output device names.
- **Platform boundaries:** keep OS-specific logic behind interfaces in
  `lib/src/platform/` ([docs/platform.md](platform.md)).
- **File size:** aim to keep files under ~200 lines; split along cohesive
  responsibilities.
- **Formatting:** run `dart format <exact edited files>` rather than formatting
  whole directories so unrelated diffs stay out of PRs.
- **Serial async work:** use `SerialChain`
  (`lib/src/foundation/async/serial_chain.dart`), never a hand-rolled
  `_tail.then`. Debug builds assert if a task calls `run` on its own chain
  while still executing; hop out via a captured outer zone (`_homeZone`) if
  re-entry is required. Intentional non-`SerialChain` queues: `MediaKitEngine`,
  `PluginWriteQueue`, per-key queues in `PluginRunLog`, and `WaveformLoader`
  (a gate, not a queue).
- **Times of day:** always format with `timeOfDayText`
  (`lib/src/foundation/format/time_of_day_text.dart`) in 24 h format, never
  the OS 12/24 h setting.

## Riverpod

- Every `.family` provider must use `autoDispose` (Riverpod 3 keeps non-autoDispose
  families alive indefinitely, causing per-tile leaks). Exception: the three
  cloud browse families (`cloud_browse_services.dart`), one entry per kind, hold
  which cached pages are valid.
- Watch the narrowest possible state: list tiles use `.select` on shared
  providers (`isCurrentTrackProvider(id)`, `isFavoriteProvider(id)`), never
  per-row streams or whole `nowPlayingProvider`.
- Inject startup dependencies through `ProviderScope` overrides in
  `lib/hilody.dart` so tests override them the same way.
- No provider retries by itself (`retry:` on the root `ProviderScope`). One that
  needs it declares its own `retry:` with the reason.

## Use what exists

Before writing a helper, check this table. `tool/check_reuse` (run by
`tool/check static`) fails when code re-implements one of these; its message
names the rule id and points here. Run `tool/check_reuse --list-rules` for all
active rule ids.

- **Excusing a hit:** place `// reuse-ok: <rule-id>: <reason>` on the hit line
  or the line directly above it. A stale marker (no hit), unknown rule id, or
  empty reason fails the gate.
- **Duplicate top-level functions (`dup-top-level-name`):** defining a second
  public top-level function with an existing name fails unless every definition
  carries a marker.
- **Adding a rule:** add the rule row in `tool/check_reuse`, add one canary
  file under `tool/architecture_lint/test/fixtures/reuse_canaries/` (verified
  by `tool/architecture_lint/test/check_reuse_test.dart`), and mark legitimate
  survivors. Patterns are POSIX ERE (`\b`, `\s`, `\w` outside brackets only;
  `[[:alnum:]_]` inside).
- **Test fakes and waits:** scenario doubles that extend a shared fake carry
  `// reuse-ok: test-fake: <reason>`. Custom wait helpers carry
  `// reuse-ok: test-settle-def: <reason>`. Real sleeps in `test/`
  (`Future.delayed(Duration(...))`, variable delays, split `.delayed(`, or
  `dart:io` `sleep(`; one-line `Future.delayed(Duration.zero)` is allowed) fail
  `test-real-sleep` unless marked with
  `// reuse-ok: test-real-sleep: <class>: <reason>`, where `<class>` is one of
  `negative-wait`, `negative-past-interval`, `clock-under-test`,
  `simulated-latency`, `setup`, `still-true`, `toolkit`, `external-poll`, or
  `slow-spawn` (the class is a convention; `tool/check_reuse` does not check it). Prefer waiting on
  the observable result (`until`, `pumpUntil`, `settleIo`, a fake `Completer`,
  or `pumpEventQueue`). A converted wait must prove its condition is false
  before the trigger. `settleIo` drains in-memory work only; real file,
  isolate, socket, or stopwatch work must wait via `until` or `pumpUntil`.

| Need | Use | Where | Rule |
|---|---|---|---|
| Equality of lists, sets, maps | `collection` equalities in `domain/`, `listEquals` / `setEquals` / `mapEquals` elsewhere | Flutter foundation, `package:collection` | `list-equality` |
| Serial async queue | `SerialChain` (`run`, `whenIdle`, `whenSettled`, `close`, `onDrain`); fire-and-forget via `unawaited` | `lib/src/foundation/async/serial_chain.dart` | `serial-chain` |
| Duration text | `formatClock` | `lib/src/foundation/format/duration_clock.dart` | `clock-text` |
| Time of day (24 h) | `timeOfDayText` | `lib/src/foundation/format/time_of_day_text.dart` | `time-of-day` |
| File size, kHz | `formatBytes`, `downloadedOf`, `formatKhz` | `lib/src/foundation/format/size_text.dart` | `byte-size` |
| Short date | `dayText` (`dd/MM/yyyy`), `dayMonthText` (`dd/MM`) | `lib/src/foundation/format/date_text.dart` | `date-text` |
| Text folding | `foldDiacritics`, `asciiLower`; picker filtering via `MultiSelectionFilter` | `lib/src/foundation/text/text_fold.dart`, `packages/hilody_ui/lib/src/widgets/multi_selection_model.dart` | `text-fold` |
| Path text (no I/O) | `normalizeRootPath`, `isPathInside`, `folderKeyOf`, `fileExtensionOf`, `fileStemOf` | `hilody-cloud/packages/hilody_source_api/lib/src/posix_path.dart` | `path-helper` |
| Lyrics content hash | `lyricsContentHash` | `lib/src/lyrics/domain/lyrics_content_hash.dart` | |
| AI built-in texts | `ai_builtin_texts.dart` | `lib/src/ai/ui/ai_builtin_texts.dart` | |
| Library tab label | `libraryTabLabel` | `lib/src/library/ui/browse/library_labels.dart` | |
| Online song source status and plugin name | `remoteSourcesProvider` (`.select` one `stateOf`; `RemoteSources.unknown` while loading) | `lib/src/plugins/state/remote_sources_provider.dart`, `lib/src/media/domain/remote_sources.dart` | |
| mpv property read | `MpvPropertyRead` (`tryGet`, `tryInt`, `tryDouble`) | `lib/src/playback/data/mpv_options.dart` | `mpv-property` |
| Read or write a setting with fallback | `readSetting` / `writeSetting` | `lib/src/platform/domain/setting.dart` | `settings-decode` |
| Playable track check | `isPlayableTrack`, `PlayableQueue`; SQL `playableTrackWhere` | `lib/src/media/domain/track_playable.dart`, `lib/src/database/track_visibility.dart` | `playable-rule` |
| Add all to Favorites | `favoriteAllRow` + `addAllToFavoritesAndSay` | `lib/src/library/ui/menus/` | `favorites-all` |
| Start playback | `PlayRequests.begin()` then `playIds` (contract in `docs/library.md`) | `lib/src/library/state/play/play_requests.dart` | `play-start`, `play-request` |
| List filter and Back/Esc layer | `ListFilter`, `PageLayerScope` | `lib/src/library/ui/browse/` | `page-layer` |
| Plugin run failure mapping | `classifyFault` -> `RunFault` | `lib/src/plugins/domain/run/run_fault.dart` | `run-fault` |
| Confirm / destructive confirm | `confirmAction`, `KDestructiveButton` | `packages/hilody_ui/lib/src/widgets/k_dialog.dart`, `packages/hilody_ui/lib/src/widgets/k_destructive_button.dart` | `confirm-dialog`, `destructive-color` |
| A page over the whole app | `showKFullPage` (root navigator, Esc closes) | `packages/hilody_ui/lib/src/widgets/k_dialog.dart` | `raw-page-route` |
| A page that shrinks into a button and stays alive | `KMorphSheet`, `KMorphTarget` | `packages/hilody_ui/lib/src/widgets/morph/` | — |
| A pull-down page that grows out of a button, or shrinks into one | `KPullPage(growsFrom:, shrinksTo:)` / `KPullPageRoute(…)` | `packages/hilody_ui/lib/src/widgets/pull/` | — |
| Say something, one button | `showNotice` | `packages/hilody_ui/lib/src/widgets/k_dialog.dart` | — |
| Dialog with choices or fields | `KFormDialog` (`KInputDialog` for a text field over the keyboard) | `packages/hilody_ui/lib/src/widgets/k_form_dialog.dart` | `raw-alert-dialog` |
| Dialogs and sheets | `showKDialog`, `showKSheet` (root navigator by default) | `packages/hilody_ui` | `raw-dialog`, `kui-raw-dialog`, `sheet-root`, `kui-scrim-45` |
| Controls, menus, text fields | the `hilody_ui` widgets (`docs/design-system.md`, Core rules) | `packages/hilody_ui` | `raw-control`, `raw-menu`, `raw-text-field` |
| "Is the user typing" (a key belongs to the text field) | `textInputFocused` | `packages/hilody_ui/lib/src/layout/text_input_focus.dart` | `text-input-focus` |
| Swipeable tab pages under a tab bar | `KTabPager` | `packages/hilody_ui/lib/src/widgets/collections/k_tab_pager.dart` | `tab-pager` |
| Page side gutter and page frame (header over a scrolling body) | `KLayout.gutterOf`, `KPageFrame` | `packages/hilody_ui/lib/src/tokens/k_layout.dart`, `packages/hilody_ui/lib/src/widgets/k_page_frame.dart` | `page-gutter` |
| Material and Cupertino widgets | `package:material_ui/material_ui.dart`, never `package:flutter/material.dart` or `cupertino.dart` | `lib/` | `material-import` |
| Plugin picture or glyph | `KImageTile` | `packages/hilody_ui/lib/src/widgets/k_image_tile.dart` | `plugin-image` |
| Playlist name input field | `edit_playlist_fields.dart` | `lib/src/library/ui/playlists/dialogs/edit_playlist_fields.dart` | `name-field-filter` |
| Plugin config checks and error line | `config_input_checks.dart`, `config_value_rules.dart`; `configFieldError` | `lib/src/plugins/domain/config/`, `lib/src/screens/plugins/config/config_texts.dart` | `config-bounds`, `config-field-error` |
| Close a modal once | `KModalCloseOnce` | `packages/hilody_ui/lib/src/widgets/k_modal_close_once.dart` | `modal-close-once` |
| Audio permission blocked check | `MediaPermissionState.audioBlocked` | `lib/src/platform/domain/media_permissions.dart` | `audio-blocked` |
| Link to a plugin page | `pluginPageLocation` | `lib/src/plugins/domain/plugin_page_location.dart` | `plugin-page-location` |
| Top route check | `routerTopLocation` | `lib/src/library/ui/router_top_location.dart` | `router-top-location` |
| Work in progress | `KSpinner`, `KProgressBar`, `KMainButton(busy:)`, `KBusyLabel` | `packages/hilody_ui/lib/src/widgets/` | `raw-progress` |
| Snack bar | `showAppSnackBar`, `showAppSnackBarOn`, `showCountdownSnackBar` | `packages/hilody_ui/lib/src/widgets/app_snack_bar.dart`, `app_snack_bar_countdown.dart` | `raw-snack-bar` |
| Copy to the clipboard | `copyText` | `packages/hilody_ui/lib/src/widgets/copy_text.dart` | `raw-clipboard` |
| Error line under a field or row | `KErrorLine` | `packages/hilody_ui/lib/src/widgets/form/k_error_line.dart` | |
| Leave your own page | `leavePage`, `leavePageWhenShown` | `lib/src/library/ui/leave_page.dart` | `page-leave` |
| ⋮ button | `KMoreButton`, `LibraryMoreButton` | `packages/hilody_ui/lib/src/widgets/k_more_button.dart`, `lib/src/library/ui/` | `more-button` |
| Data for a `ui/` file | a provider or command in `state/`, never an import of `data/` or `database/` | `lib/src/<module>/state/` | `ui-no-data` |
| Open settings at a section | `?section=` + `KRevealScope` / `KRevealTarget` | `packages/hilody_ui/lib/src/widgets/setup/k_reveal.dart` | |
| Empty state, notice, detail title, section | `KEmpty`, `KInlineNotice`, `KDetailTitle`, `SetupSection` | `packages/hilody_ui/lib/src/widgets/` | |
| Test double of `AppPaths` | `TestAppPaths.under`, `TestAppPaths.single` | `test/support/test_app_paths.dart` | `test-fake` |
| Test double of `LibraryScanCommands` | `FakeScanCommands` | `test/support/fake_scan_commands.dart` | `test-fake` |
| Test double of `DocumentPicker` | `FakeDocumentPicker` (strict; fails on unexpected calls) | `test/support/fake_document_picker.dart` | `test-fake` |
| Test double of `FavoritesController` | `FakeFavorites` (strict) | `test/support/fake_favorites.dart` | `test-fake` |
| Test double of `PlaybackCommands` | `FakePlaybackCommands` | `test/support/fake_playback_commands.dart` | `test-fake` |
| Async test settle / wait helpers | `settleIo` (in-memory only), `pumpUntil`, `until`; pure Dart `until` without `tester` | `test/support/async_settle.dart`; `hilody-cloud/packages/hilody_source_api/lib/testing.dart` | `test-settle-def` |
| Microtask-only flush | `pumpEventQueue` | `flutter_test` | |
| Test settings store and DB | `MemorySettingsStore`, `openTestDb` | `test/support/`, `test/database/support/test_db.dart` | |

## Generated code and localisation

Never edit generated files: `*.g.dart`, `*.drift.dart`, `lib/src/rust/`,
`lib/l10n/app_*.arb`, `lib/l10n/gen/`, and
`rust/crates/hilody_bridge/src/frb_generated.rs`. They are committed so clean
checkouts analyze. On a merge conflict in generated files, take either side and
regenerate.

All user-visible strings belong in `lib/l10n/parts/<part>_<locale>.arb` (see
`arbParts` in `tool/merge_arb.dart` for all 21 parts and key prefixes; `en` is
the template and `vi` must match every key). After editing parts, run:

```bash
dart run tool/merge_arb.dart && flutter gen-l10n
```

`tool/check static` runs `tool/merge_arb.dart --check` and fails on stale
merges, duplicate keys, wrong prefixes, locale mismatches, unknown files, or
unused ARB keys.

## Settings, database, and covers

- **Settings:** use `SettingsStore` (`configDir/settings.json`) exclusively
  (nothing reads the file directly); do
  not add shared_preferences or a settings DB table. Declare each key once as
  a top-level `Setting<T>` and expose it with a top-level
  `settingNotifierProvider` (never call `settingNotifierProvider` inside a
  widget or provider body). Outside a notifier, use `readSetting` /
  `writeSetting`. Register a flush hook for state that must survive a crash
  mid-action ([ARCHITECTURE.md](../ARCHITECTURE.md)).
- **Database isolate errors:** file-DB errors cross the background isolate as
  `DriftRemoteException`. For SQLite errors, unwrap `remoteCause` (`SqliteException`)
  in one helper inside `lib/src/database/`; never write `on SqliteException` in
  `lib/`. Errors from `beforeOpen` and the schema guard are nested; rely only on
  `toString()`.
- **Schema and tables:** place tables in
  `lib/src/database/tables/<module>_<group>_tables.dart` and SQL-only objects
  (FTS5, triggers, seeds) in sibling `.drift` files. Every schema change bumps
  `schemaVersion` and adds an `onUpgrade` migration step (plus a migration test
  opening a real database file from the previous version) instead of editing
  tables in place; `beforeOpen` guards schema drift after migration. Every
  schema change must update [docs/database.md](database.md)
  (`test/database/schema_doc_test.dart` verifies every table, index, and trigger
  is named there).
- **Track integrity:** every foreign key into `tracks` must explicitly specify
  `ON DELETE RESTRICT` (never `NO ACTION`, `CASCADE`, or `SET NULL`). Never use
  `INSERT OR REPLACE` on `tracks` or `play_log`; use `ON CONFLICT` helpers
  (`upsertTrackSnapshot`, `insertOrRevive`). Library reads filter with
  `visibleTrackWhere` / `isVisibleTrack`. Build FTS `MATCH` queries only with
  `ftsPrefixQuery`. Keep one writer per derived column (stored-column rule in
  `docs/library.md`).
- **SQL variable chunking:** stay below SQLite's 999 bind-parameter limit.
  Chunk `IN (...)` lists and multi-row inserts — 500 ids or rows is the default
  in `lib/src/database/` and playlist reads; single-column `IN (...)` lookups
  (such as `TrackLookupQuery`) may bind up to 900 ids per statement.
- **Transactions and extensions:** write an online track and the row
  referencing it in one transaction. Extensions never add indexes or triggers
  to public tables and track their own schema version in `extension_schema`.
- **Covers:** image files live under `cacheDir/covers/` (custom covers under
  `dataDir/custom_covers/covers/`). The database stores only the cover key,
  never a path. Build paths with `coverRelativePath` and validate DB keys with
  `isCoverKey` before file access.

## Rust

- **`unsafe` allowlist:** `rust/Cargo.toml` sets `unsafe_code = "forbid"` in
  `[workspace.lints]`; `hilody_media` and `hilody_text` use the workspace lints.
  `hilody_plugin_runtime` sets its own `unsafe_code = "deny"` and
  `clippy::undocumented_unsafe_blocks`, with `#![allow(unsafe_code)]` only in
  `src/memory.rs` (QuickJS allocator) and `src/compile_check.rs` (raw engine
  compile check). `hilody_bridge` does not use the workspace lints (generated
  FFI code needs `unsafe`); its hand-written `unsafe` lives only in
  `rust/crates/hilody_bridge/src/os.rs` (thread priority / QoS), guarded by the
  grep in `tool/check_rust`. Every block carries a `// SAFETY:` comment.
  `tool/check_rust` enforces this allowlist (plus generated `frb_generated.rs`),
  checks the cargokit patch, and runs `cargo fmt --check`, `cargo audit`,
  `cargo deny check licenses bans sources` (`rust/deny.toml`), `cargo test`
  (single-threaded + release-mode HTML tests for `hilody_plugin_runtime`), and
  `cargo clippy --all-targets -- -D warnings`. Library code forbids `.unwrap()`
  (`unwrap_used = "deny"`); tests may use it.
- **Crate boundaries and pinning:** `hilody_media`, `hilody_plugin_runtime`,
  and `hilody_text` have no FFI and never depend on each other; only
  `hilody_bridge` uses `flutter_rust_bridge` with explicit DTOs (no
  `#[frb(mirror)]`). Pin every third-party crate version in `rust/Cargo.toml`
  with a comment explaining why.
- **Panics and threads:** parse every file under `guarded` so panics become
  permanent `NativeError` values; never set `panic = "abort"`. Run work on the
  bridge pools (`rust/crates/hilody_bridge/src/pools.rs`) rather than ad-hoc
  threads. The only two per-call thread exceptions are:
  - `hilody-lyrics` (`rust/crates/hilody_bridge/src/api/lyrics.rs`): avoids a
    dead mount wedging a pool; 10 s timeout, cap of 2 stuck threads.
  - `plugin-js-check` (`rust/crates/hilody_plugin_runtime/src/compile_check.rs`):
    8 MiB compile-only check outside the worker pool.
  Bump a scan pass version only on success or permanent error; leave it alone
  on transient errors (`NativeError.transient`: `Timeout`, `Cancelled`, busy or
  dropped mounts).
- **No process globals in plugin runtime:** `PluginRuntime` owns its threads,
  job registry, and late-answers drain (`reset` cancels jobs, `shutdown`/`Drop`
  join threads). The bridge's `init_app` installs the quiet panic hook and
  `guard::install_hook` once per process and keeps the Android log level at
  `Warn`.
- **Vendored cargokit Android bindgen patch:**
  `rust_builder/cargokit/build_tool/lib/src/android_environment.dart`
  (`buildEnvironment()`) sets `CLANG_PATH` to the NDK clang and sets
  `LIBCLANG_PATH` to the NDK's libclang (`<prebuilt>/lib`, `<prebuilt>/bin` on
  Windows) when the environment does not already set it. `rquickjs-sys` ships
  no Android bindings, so `bindgen` runs during Android builds and would fail
  on NixOS if host wrapped clang injected glibc headers (`gnu/stubs-32.h`). On
  hosts that have `/usr/include` (such as Ubuntu CI), also set
  `BINDGEN_EXTRA_CLANG_ARGS=--sysroot=<NDK sysroot>` (see
  `.github/workflows/build.yml`). Keep the patch between
  `// hilody-local-patch: android bindgen env (see docs/code-standards.md)` and
  `// hilody-local-patch end`; `tool/check_rust` fails if the marker,
  `'CLANG_PATH'`, or `'LIBCLANG_PATH'` is missing. Re-apply after re-vendoring
  cargokit.

## Tests

- Ship tests for both the happy path and failure cases of new logic.
- **Test state, not pixels:** assert selection and toggle state through
  semantics (`isSemantics`, `bySemanticsSelected`, `byToggledState`) or helpers
  in `packages/hilody_ui/test/support/finders.dart` (`byCheckState`,
  `byIconButton`, `bySelected`, `byToggled`). Never assert widget types or raw
  icons (`find.byIcon(KIcons.check)`, `find.byType(Switch)`) as proof of state;
  keep layout tests inside the widget's own test in `packages/hilody_ui`.
- **Tooltips under `material_ui`:** `find.byTooltip` does not match
  `material_ui` `Tooltip` or `KIconButton` (kept out of semantics); use
  `byIconButton` or a widget predicate as in `test/shell/shell_test.dart`.
- **Gate self-tests:** `tool/architecture_lint/test/check_reuse_test.dart`
  verifies every `tool/check_reuse` rule matches its canary, and
  `tool/architecture_lint/test/check_names_test.dart` verifies `tool/check_names`.
- **Local vs CI runs:** run the narrowest tests while iterating, and
  `tool/check` (or `tool/check --rust`) before opening a PR. Run flake/repeat
  loops on CI by labeling the PR `repeat-tests` (`.github/workflows/repeat-tests.yml`,
  `tool/repeat_tests.sh`; default 20 runs across 4+ runners, customizable via
  `.github/repeat-tests.txt` with `runs: <1..50>`), never in local loops.
- Real-app integration tests: see [docs/integration-tests.md](integration-tests.md).

## Commits

Use conventional commits (`feat:`, `fix:`, `refactor:`, `test:`, `docs:`,
`ci:`), focused scope, and no secrets.
