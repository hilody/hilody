# Plugins

Read when changing `lib/src/plugins/` or `lib/src/screens/plugins/` (package
parsing, zip security, catalog repositories, install/update/repair/remove,
config store, `PluginRunner`, fetch/SSRF policy, run logs, Free rule, or
plugin store screens).
For the public author contract and manifest/config/seekbar schemas see
[plugin-host-api.md](plugin-host-api.md); for Rust QuickJS runtime and FFI
internals see [plugin-runtime.md](plugin-runtime.md); for database table
definitions see `docs/database.md`; for seek bar rendering see
[seek-bar.md](seek-bar.md#plugin-skins-and-lottie-thumb).

## Module map and boundaries

Hilody ships zero built-in plugins; packages come from `hilody/hilody-plugins`
or user-added repositories, files, or URLs.

- `lib/src/plugins/domain/`: plain Dart (no Flutter, Drift, or `dart:io`) —
  `package/`, `config/`, `catalog/`, `install/` (ids, `diffUpdate`,
  `free_rule.dart`, `ScriptChecker`), `net/`, `run/` (`PluginRunRequest`,
  `RunOutcome`, `RunFault`, `PluginEngine`, `SourceLyricsPort`), `logs/`
  (`LogRedactor`), `search/` (`store_search.dart`).
- `lib/src/plugins/data/`: Drift stores (`store/`), `HttpFetcher` /
  `PluginHttpClient` (`net/`), install/repo/sweep services (`install/`, `repos/`),
  `RustScriptChecker` (`native/`), `PluginRunner` / `RustPluginEngine` /
  `HttpPluginFetchHandler` / `StreamFetchHandler` (`run/`), `PluginRunLog` (`logs/`).
- `lib/src/plugins/state/`: Riverpod providers (`pluginServicesProvider`,
  `pluginActionsProvider`, `pluginRunnerProvider`, `remoteSourcesProvider`,
  `sourceLyricsPortProvider`, `storeViewProvider`, `configFormProvider`).
- `lib/src/screens/plugins/`: UI importing only `plugins/{domain,state}`,
  `packages/hilody_ui`, and settings frame widgets.

`SourceLyricsPort` (`lib/src/plugins/domain/run/source_lyrics_port.dart`,
`sourceLyricsPortProvider`) decouples `lyrics` from `online`: `online`
implements it (`OnlineSourceLyrics`) without violating the module DAG.

## Package and zip security invariants

Schemas and field limits live in [plugin-host-api.md](plugin-host-api.md#manifest).
Security and parser invariants enforced in `lib/src/plugins/domain/package/`:

- **Raw manifest preservation.** `parseManifest` never re-encodes; storage keeps
  the original `plugin.json` text (leading BOM stripped) so unknown fields
  survive for future versions. Unknown fields are ignored except inside strict
  `seekbar` validation.
- **Untrusted `metadata.regexp`.** Compiles as a Dart `RegExp` (max 500 code
  points), but must never run unbounded on the UI isolate (see
  [online-sources.md](online-sources.md#ui-architecture-and-state-invariants)).
- **No secret config format.** Every config value is plain text; `secret` or
  any unknown format fails install with `UnknownConfigFormat`.
- **Host allowlist and wildcard denylist (`host_rules.dart`, `wildcard_denylist.dart`).**
  Only public DNS names (no IPs, single-label, or local suffixes) pass manifest
  validation; resolved IPs are checked again at request time. `*.` wildcards are
  allowed **only** on `streaming` (max 10 distinct), denied on shared-hosting
  bases and country registry suffixes (e.g. `*.co.uk`, `*.com.vn`). A wildcard
  matches exactly one DNS label (`[a-z0-9-]{1,63}`), never apex or deeper labels
  or trailing `.`. `hostSetCovers(consented, candidate)` allows a plain host
  under a consented wildcard, while a wildcard is covered only by the same
  wildcard.
- **Seekbar and Lottie render-time DoS bounds.** `seekbar` packages carry no
  `src/*.js` (`CodeNotAllowed`), no `hosts`, and no `config`. `readSeekbarSpec`
  runs strict at install and lenient at load (`PluginRows.manifestOf` retries
  with `lenientSeekbar: true` and logs once per plugin without its id). Only
  referenced `assets/` files are inflated; images are header-checked without
  decoding (`image_header.dart`: PNG/WebP, no APNG/animated WebP, <= 512 KiB,
  <= 2048 px/side). `checkLottieFull` (`lottie_rules.dart`) runs at **both**
  install and load (`SeekSkinLoader.decodeLottie`) and returns canonical
  re-encoded JSON bytes (`utf8(jsonEncode(tree))`) that the renderer must parse
  instead of the original file (preventing duplicate-key parser divergence).
  `lottie` (`^3.8.2`) is confined to `packages/hilody_ui` (`KLottieThumb`).
- **`PackageProblem` variants (`package_problem.dart`).** Sealed hierarchy (20
  variants, `detail` sanitised and capped at 200 code points): `InvalidManifest`,
  `UnknownConfigFormat`, `NeedsNewerApp`, `UnsupportedKind`, `UnsupportedFeature`,
  `InvalidHost`, `InvalidWildcardHost`, `WildcardHostNotAllowed`,
  `SharedHostingWildcard`, `TooManyWildcardHosts`, `NotAZip`, `PackageTooLarge`,
  `UnsafeEntry`, `CodeNotAllowed`, `TooManyEntries`, `MissingManifest`,
  `MissingScript`, `ScriptNotUtf8`, `MissingAsset`, `InvalidAsset`.
- **Zip bomb and traversal defense (`zip_reader.dart`, `package_reader.dart`).**
  `readPackage` runs in `Isolate.run` (<= 5 MiB; 1 MiB seekbar).
  `zip_directory_scan.dart` pre-scans the central directory before `archive`
  allocates: rejects zip64, multi-disk, > 50 entries, > 1 KiB name/extra/comment,
  trailing EOCD bytes, header mismatches, or overlapping ranges. Every entry
  name (ignored ones too) rejects NUL, `\`, leading `/`, drive letters, `..`,
  symlinks, and case-insensitive duplicates (`UnsafeEntry`). Total declared size
  across all entries must be <= 5 MiB (1 MiB seekbar). One wrapper folder is
  stripped (skipping `__MACOSX/` and `.DS_Store` for that check, though they
  still count toward name/size caps). Only `plugin.json`, `icon.png`, flat
  `src/*.js` (all helpers included), or referenced seekbar `assets/` inflate.
  Stored/deflate only (unencrypted); deflate streams through
  `ZLibDecoder().decodeStream(..., raw: true)` into fixed-size `CappedOutput`
  (never eager `Inflate(bytes)`), checking exact size + CRC32. Bad icons drop
  silently.

## Catalog, network, and SSRF policy

Code: `lib/src/plugins/domain/{catalog,net}/` and `lib/src/plugins/data/{net,repos}/`.

- **Catalog parsing (`catalog.dart`, `catalog_codec.dart`).** Body <= 1 MiB,
  <= 500 entries, relative `path`/`icon` resolved against final post-redirect
  URL and stored normalized in `plugin_repos.catalog_json` (if normalized JSON
  exceeds 1 MiB, add/refresh fails `tooLarge`). Bad `sha256` or `size` drops the
  entry (never skips integrity check); duplicate slugs keep the first; bad
  `icon` drops only the icon. Entries with newer `apiVersion`, unknown `type`,
  or unsupported `features` (currently `supportedPluginFeatures = {'seekbar.lottie'}`)
  are retained with `CatalogEntry.needsNewerApp` (shown as non-installable).
  `canonicalRepoUrl` lower-cases scheme/host, strips default port/fragment/bare
  `/` and serves as repository identity.
- **Address classes (`address_class.dart`, `address_rules.dart`).** DNS results
  classify as `public`, `local` (loopback, RFC 1918, CGNAT, link-local, ULA,
  site-local), `refused` (`0/8`, `::`, multicast, broadcast, reserved,
  documentation, transition), or `mixed` (disagreeing answers). IPv4-mapped
  IPv6 and NAT64 inherit the embedded IPv4 class. `198.18.0.0/15` is treated as
  `public` so fake-ip TUN proxies (Clash, mihomo, sing-box) work; known limit:
  fake-ip proxies that also return private ULA IPv6 produce `mixed` and are
  refused. Local-looking names resolving to public IPs are refused. Public
  destinations require `https`; user-typed local repositories may use `http`.
  Public catalogs may reference only public `https`; local catalogs may
  reference local (`http`/`https`) or public `https`.
- **`HttpFetcher` (`net/fetcher.dart`).** Policies: `repo` (1 MiB),
  `package` / `link` (5 MiB), `icon` (64 KiB). New `HttpClient` per call,
  `findProxy` `DIRECT`, no `badCertificateCallback`. Resolves DNS once, checks
  all answers, dials only pinned IPs (`pinnedConnectionFactory`), and performs
  TLS SNI/cert validation against the original hostname. Follows up to 3 manual
  redirects (non-persistent connections); once any hop is `public`, subsequent
  hops stay `public`. Connect 10 s, total 20 s; timeout/cancel completes result
  first, then `close(force: true)`. Stops immediately at first byte past cap.
  No `FetchFailure` carries an address or body.
- **`RepoAddressGuard` (`repos/repo_address_guard.dart`).** Package/icon fetches
  from a stored repository use `effectiveAddressKind(stored, fresh)`: `public`
  wins (stored `local` resolving `public` upgrades to public rules), refresh
  never downgrades `public` to `local`, and refused/unresolvable lookups fail
  closed (cached 60 s on success).
- **Icons (`PluginIconCache`).** Catalog icons cached in memory (8 MiB LRU,
  64 KiB cap, PNG header check, 60 s failure memo, deduped in-flight);
  installed icons re-pass `iconProblem` on read.

## Storage, write queue, and lifecycle

Code: `lib/src/plugins/data/{store,install,repos}/`; wiring in
`pluginServicesProvider` and `pluginActionsProvider`. `pluginServicesProvider`
uses `ref.read` once so container rebuilds never create a second write queue.

- **Install IDs (`install_id.dart`).** `repoInstallId(canonicalRepoUrl, slug)` =
  `plugin-` + 32 hex chars (128-bit hash); `fileInstallId(name, author)` uses
  manifest `name` + `author` (not a trust boundary — enforced by `sameOrigin`
  during install/update).
- **Write queue (`PluginWriteQueue`).** Strictly serializes all mutations
  (install, update, repair, remove, config writes, repo add/remove, refresh DB
  writes). Network downloads run **outside** the queue. Its first job always
  runs `findMissing` then `PluginSweeper.sweep` (deleting orphan package folders
  and orphan `plugin-logs/*.jsonl*` files; if live rows cannot be read, deletes
  nothing). A job never awaits another `queue.run`.
- **Rows and tombstones (`PluginRows`, `PluginConfigStore`).** Plugin rows are
  never deleted: removal sets `removed_at`, clears `package_dir`, and deletes
  `plugin_data`; reinstalling the same id revives the row with empty config and
  new consent. `updated_at` is monotonic `MAX(now, updated_at + 1)`. Manifests
  cache per `(install_id, updated_at)`. `PluginConfigStore.setValue` validates
  against the effective field (merging user choices for `custom` selects),
  enforces 64 KiB cap, and guards writes so a race with removal changes nothing.
  `adaptToForm` preserves stored values only when field mode/format match and
  the value still fits.
- **Package folders (`PluginFiles`).** Stored under
  `<dataDir>/plugins/<installId>/v<version>-<epochMs>/` (names validated before
  I/O; never follows symlinks). Write order: write and flush new folder -> DB
  transaction (`installOrRevive`, or `switchPackage` + `adaptToForm`) -> delete
  old folder (failed deletes cleaned by sweeper). `readPackage(row)` verifies
  folder `plugin.json` matches DB `manifest_json` (16-entry cache; errors not
  cached).
- **Held packages (`HeldPackages`).** `prepareFromRepo`, `prepareFromFile`
  (5 MiB + 1, 10 s read cap), and `prepareFromLink` unpack in isolate, run
  `ScriptChecker` on **every** `src/*.js` (10 s each; unavailable native library
  refuses package), and verify `catalogMatches` (kind, version, hosts, sha256,
  size). Holds at most 2 packages in memory (128-bit token, 10 min TTL) with an
  `InstallSnapshot`; install re-checks `sameAs`, `sameOrigin`, kind rules
  (`translate` <-> `ai-translate` only), and version order under the plugin's
  exclusive `RunGate` lease.
- **Updates, repair, and restore.** Updates check `resolveUpdate` and skip
  Free-locked streaming plugins and plugins flagged for host review without
  downloading. A package adding unconsented hosts returns `InstallNeedsReview`
  and is never installed silently. `repair` re-downloads repo/link packages
  (same version requires matching `package_sha256`; file installs require
  `repairFromFile`). `pluginRestoreProvider` runs `restorer.restoreAtStartup()`
  and is triggered via `watchPluginRestore` (`lib/src/screens/plugins/common/restore_trigger.dart`)
  from `StorePage` and `SettingsRootPage` (opening the store also calls
  `StoreOps.onOpen()` -> `refreshStale()` + `restoreMissing()`).
  `PluginActivity` stays unloaded until startup scan lands; `StreamingGate`
  syncs disk observations via `adoptFolderState` without touching DB.
- **Android backup exclusions.** `backup_rules.xml` (Android <= 11) and
  `data_extraction_rules.xml` `<cloud-backup>` (Android 12+) exclude
  `data/plugins` and `data/plugin-logs` (DB restores rows and restore flow
  re-downloads packages); `<device-transfer>` includes both.

## Run pipeline

Code: `lib/src/plugins/{domain,data}/run/`, `lib/src/plugins/data/logs/`.
All five consumers (`ai`, `lyrics` online lookup, `lyrics` translation, `online`
search/browse/stream, and `SourceLyricsPort`) execute plugins exclusively
through `PluginRunner.run`.

**Execution order:** shared `RunGate` lease -> `PluginPauses` check -> read row,
manifest, cached package, config + storage snapshot (`PluginConfigStore.read`,
`PluginStorageStore.read`) -> required-config check (`RunNeedsConfig`) ->
`RunAdmission` slot -> `engine.begin()` -> `RustPluginEngine.run`/`runStreaming`
-> `mapEngineResult` -> guarded storage write-back -> `RunLogRecorder` ->
optional `PluginPauses` update. `PluginRunner.run` never throws.

- **`PluginRunRequest` (`run_request.dart`).** Fields: `installId`, `script`,
  `input`, `timeout`, `configAppend` (declared `text` input fields only, max
  1000 chars, appended with `\n`, never persisted or treated as user endpoint),
  `kinds` (enforces expected `PluginKind` set; mismatch -> `RunUnavailable(notInstalled)`),
  `logInput` (default `true` for `search`/`lyrics`, `false` otherwise), `stream`
  (`StreamOptions {idle, onEvent}`), `persistStorage` (default `true`; `false`
  for `ai-chat` and `autocomplete`), `urgent` (priority admission, 5 s wait),
  and `pausesOnRateLimit` (default `true`; `false` for streaming `lyrics` runs).
- **`RunGate` (`run_gate.dart`).** Shared leases per `installId` for runs;
  exclusive lease around install/update/repair/remove cancels active runs'
  `changed` token (`RunCancelled(pluginChanged)`), waits up to 2 s, and reopens
  on completion. Runs waiting on admission before dispatch restart automatically
  on the new row.
- **`RunAdmission` (`run_admission.dart`).** Normal runs share 4 slots
  (`runtimeWorkerCount`) with a priority FIFO for `urgent: true` waiters
  (bounded by `urgentAdmissionWait` = 5 s -> `RunBusy`). Streaming runs use a
  separate app-lifetime 1-slot `streamRunAdmissionProvider` (10 s wait ->
  `RunBusy`; same-tick grant + timeout releases slot and returns `RunBusy`).
  Wall time passed to Rust is `min(90 s, timeout + 9 * 100 ms)` (300 s cap for
  streaming); outer deadline is wall + 30 s (`outerDeadlineGrace`).
- **Storage write-back (`PluginStorageStore`).** When `persistStorage` is true,
  the run finished cleanly (`Ok` or `ScriptError`, not cancelled/switched/timed
  out), and `storageJson` changed, the runner awaits a write-queue job guarded
  by `storage_rev = <setup rev>` and live row `updated_at = <setup updated_at>`
  while still holding the gate lease (admission slot already released).
  `PluginActions.clearStorage` clears `storage_json` and increments `storage_rev`.
- **Fetch and stream handlers (`fetch_handler.dart`, `stream_fetch_handler.dart`, `plugin_http.dart`).**
  Per-run closure validates `install_id`, checks run-start consent snapshot,
  enforces `https` public host (or saved user `format: url` endpoint with its
  port; never manifest defaults or `configAppend`), filters forbidden headers,
  applies per-plugin 100 ms spacing (`PluginLimiter`, failing `network` if < 1 s
  remains), dials pinned public IPs only (no redirects, 10 s connect, total =
  `deadline_ms`, 4 MiB body cap for one-shot; 64 KiB chunks / 16 MiB body for
  streamed), and passes 429/503 through as `ok` while recording
  `JobContext.rateLimitSeen`. Streaming runs bind one `StreamTable` per dispatch
  (max 2 streams), sealed on cancel and disposed at run end.
- **Pauses (`PluginPauses`).** In-memory per `installId`; started only by
  `PluginRunner` on `RunScriptError(kind: rateLimited)` when
  `request.pausesOnRateLimit` is true (duration = `retryAfter` clamped 1 s..15 m,
  else 60 s).
- **Run log and redaction (`PluginRunLog`, `LogRedactor`).** Writes redacted
  JSONL to `<dataDir>/plugin-logs/<installId>.jsonl` (rotates to `.jsonl.1` at
  512 KiB, 7-day retention, max 500 read entries, > 64 KiB parsed on isolate).
  Records failed runs, `reportRejectedOutput` (`invalidResponse` with fixed
  reason), and `RunOk` runs with console output; streaming failures keep only
  status, error kind, and leading `ai:<code>`. `LogRedactor` merges overlapping
  spans into `***` for user settings (>= 4 chars + URL parts + >= 8 char
  tokens), pre/post storage values (>= 8 chars), `configAppend`, sensitive
  request/response headers (`Authorization`, `Cookie`, `Set-Cookie`, `*token*`,
  `*key*`, capped at 256 mask values — overflow collapses message/stack/console/paths
  to `…`), path segments >= 16 `[A-Za-z0-9_-]` chars, and input strings when
  `logInput` is false. Defence in depth only.

### Canonical `RunFault` mapping

`classifyFault(outcome, {fetchWinsOnFailed})` (`lib/src/plugins/domain/run/run_fault.dart`)
is the single cross-feature fault classifier (13 kinds, no free text, never
interpolated into logs). Clean `RunOk`, `RunCancelled`, `RunBusy`, `RunPaused`,
`RunNeedsConfig`, and `RunUnavailable` return `null` and stay in each feature's
exhaustive switch. Other module docs link here instead of repeating this table.

| `RunFaultKind` | Lyrics | Translation | Online | AI chat |
|---|---|---|---|---|
| `rateLimited` | rate limited (wait) | rate limited (pause end / wait) | `rateLimited` | rate-limit card (`retryAt`) |
| `quota` | rate limited | `quota` | `rateLimited` | by `ai:<code>` |
| `network` | network | network | `network` | network card |
| `timeout` | network | network | `timeout` | timeout card |
| `auth` | server | bad key | `authRequired` (`stream`) / `authFailed` (page) | by `ai:<code>` |
| `invalidOutput` | invalid | invalid response | `invalidOutput` | bad-request (fetch) / plugin error |
| `gone`, `unsupported` | server | server | `gone` / `unsupported` | by `ai:<code>` |
| `blockedHost`, `notConsented` | server | server | `blockedHost` / `server` | host-not-allowed (fetch) / `ai:<code>` |
| `server`, `invalidRequest`, `internal` | server | server | `server` / `server` / `internal` | by `ai:<code>` or fetch rule |

## Free rule and `RemoteSources`

`streamingSlotHolders` / `lockedStreamingIds` / `streamingInstallAllowed`
(`lib/src/plugins/domain/install/free_rule.dart`) define the single Free-tier
limit (`freeStreamingLimit = 2`) checked against
`proFeatureStatusProvider(ProFeature('plugins.multi-streaming'))`.

Without Pro, at most 2 live streaming installs hold active slots in priority
order: (1) recently used live installs with a present folder (`plugins.streamingSlot`,
JSON list of up to 8 install ids newest-first, managed by
`streamingSlotPreferenceProvider`), (2) other live installs with a present
folder oldest-first, (3) live installs missing their folder oldest-first (so
deleting a folder never bypasses the cap). `StreamingGate` enforces this on
every streaming write (install, revive, update, repair, restore); existing slot
holders may still update or repair.

`remoteSourcesProvider` (`lib/src/plugins/state/remote_sources_provider.dart`,
app-lifetime `Provider<RemoteSources>`) evaluates `stateOf(RemoteTrackInfo?)`
(`available`, `removed`, `locked`) from `PluginRows.watchStreaming()`, Pro
status, `plugins.streamingSlot`, and `PluginActivity.missing` (nothing is
locked before startup scan lands; initial/error state is `RemoteSources.unknown`).
`pluginSourceAccount` (`plugin_row_types.dart`) is the sole builder of
`install:<installed_at>`.

## Screens and state boundaries

Routes (`lib/src/screens/plugins/plugin_routes.dart`, `PluginPaths`):

- `/settings/plugins` (optional `?kind=lyrics|translate|streaming|aiChat|seekbar`
  pre-fills the search box with the kind's first `#tag` via `storeSearchForKind`).
- `/settings/plugins/repositories` (`RepositoriesPage`).
- `/settings/plugins/p/:installId` (`PluginPage`, supports `?section=config`
  via `pluginPageLocation`).
- `/settings/plugins/p/:installId/logs` (`PluginLogsPage`).

State seams (widgets never import `plugins/data/`):

- `storeOpsProvider` (`StoreOps`), `storeActionsProvider` (`StoreActions`),
  `installOpsProvider` (`InstallOps`), `configOpsProvider` (`ConfigOps`),
  `storeViewProvider`, `pluginPageProvider`, `configFormProvider`,
  `pluginLogEntriesProvider` / `pluginLogOpsProvider`.
- Store search (`store_search.dart`) parses `#` kind tags (`lyrics`,
  `translate`, `streaming`, `aiChat`, `seekbar` aliases `#seekbar`/`#seek`) ANDed
  with `StoreFilter`; cosmetic kinds (`cosmeticPluginKinds` = `{seekbar}`) are
  hidden only among uninstalled entries unless explicitly searched/filtered
  (`storeKindVisible`).
- `RemovePluginDetails` (`remove/remove_plugin_dialog.dart`) shows what is
  deleted vs retained per kind (`lyrics`, `streaming`, `ai-chat`, `translate` /
  `ai-translate`; `seekbar` removes package only and resets active seek bar
  settings via `remove_flow.dart`).
- `ConfigCommit` (`config/config_commit.dart`) serializes per-field writes,
  drops superseded pending values, clears overrides equal to defaults, and
  survives editor dispose (`KFieldRows` also commits on dispose).

## Fixture maintenance

`test/plugins/fixtures/manifests/` holds 44 frozen `plugin.json` files
(`<type>__<slug>.json`) for non-seekbar kinds (seekbar samples live in
`test/plugins/fixtures/seekbar/`). `test/plugins/domain/manifest_corpus_test.dart`
verifies every frozen manifest parses cleanly and that all 13 frozen streaming
manifests retain their 10 contract script keys plus `tab`.

To refresh the corpus from a `hilody-plugins` checkout:

1. Copy desired `src/<type>/<slug>/plugin.json` files into
   `test/plugins/fixtures/manifests/<type>__<slug>.json`.
2. Update the source commit hash in `test/plugins/fixtures/manifests/README.md`
   and the expected counts in `test/plugins/domain/manifest_corpus_test.dart`.
3. Run `flutter test test/plugins/domain/manifest_corpus_test.dart` and
   optionally `compat_repo.rs` (see [plugin-runtime.md](plugin-runtime.md#tests-and-compat_repo)).
