# Plugins

Read when changing `lib/src/plugins/` or `lib/src/screens/plugins/` (package
parsing, zip security, repos, install/update/repair/remove, config store,
`PluginRunner`, fetch/SSRF policy, run logs, Free rule, or store screens).
See [plugin-host-api.md](plugin-host-api.md) for the author contract/schemas,
[plugin-runtime.md](plugin-runtime.md) for Rust/FFI internals,
[skins.md](skins.md) for declarative skins stored in the same module, and
[database.md](database.md) for tables.

## Module map and boundaries

Hilody ships zero built-in plugins; packages come from `hilody/hilody-plugins`
or user repositories, files, or URLs.

- `lib/src/plugins/domain/`: plain Dart (no Flutter, Drift, `dart:io`) —
  `package/`, `skins/`, `config/`, `catalog/`, `install/` (`diffUpdate`,
  `free_rule.dart`, `ScriptChecker`), `facts/` ([Static facts](#static-facts)),
  `net/`, `run/` (`PluginRunRequest`,
  `RunOutcome`, `RunFault`, `PluginEngine`, `SourceLyricsPort`), `logs/`
  (`LogRedactor`), `search/`.
- `lib/src/plugins/data/`: Drift stores (`store/`), skin storage/install/update
  (`skins/`), `HttpFetcher` / `PluginHttpClient` (`net/`), install/repo/sweep
  (`install/`, `repos/`), `RustScriptChecker` (`native/`), `PluginRunner` /
  `RustPluginEngine` / `HttpPluginFetchHandler` / `StreamFetchHandler` (`run/`),
  `PluginRunLog` (`logs/`).
- `lib/src/plugins/state/`: Riverpod providers (`pluginServicesProvider`,
  `pluginActionsProvider`, `pluginRunnerProvider`, `remoteSourcesProvider`,
  `sourceLyricsPortProvider`, `storeViewProvider`, `configFormProvider`, plus
  `skins/` providers for the skin store and playback adapter).
- `lib/src/screens/plugins/`: UI importing only `plugins/{domain,state}`,
  `packages/hilody_ui`, `screens/store_frame/`, and settings frames.
- `lib/src/screens/store_frame/`: shared catalog store frame (`StoreFrame`,
  `StoreRepoBanner`) built on `KPage.slivers` and `KStore*` widgets, reused by
  both Kho plugin (`StorePage`) and Cửa hàng skin (`SkinStorePage`).

`SourceLyricsPort` (`lib/src/plugins/domain/run/source_lyrics_port.dart`,
`sourceLyricsPortProvider`) decouples `lyrics` from `online` (`OnlineSourceLyrics`).

## Package and zip security invariants

Schemas and field limits live in [plugin-host-api.md](plugin-host-api.md#manifest).
Security and parser invariants enforced in `lib/src/plugins/domain/package/`:

- **Raw manifest preservation.** `parseManifest` never re-encodes; storage keeps
  the original `plugin.json` text (leading BOM stripped) so unknown fields
  survive for future versions.
- **Kinds.** `pluginKindOf` (`plugin_kind.dart`) is the one place a kind comes
  from, for manifests and catalogs: the roles of the script names plus `usesAi`
  ([Script names](plugin-host-api.md#script-names)). The seven kinds (`lyrics`,
  `translate`, `ai-translate`, `streaming`, `metadata`, `ai-chat`, `web`) are the
  app's own words, stored in `plugins.kind`. `web`
  ([Web scripts](plugin-host-api.md#web-scripts)) beside another role is
  ignored.
- **Older form.** `old_script_names.dart` renames, in memory only, a manifest
  written with `metadata.type` and one-word script names, and marks it
  `oldForm`: its `lyrics.get` takes a bare id and it gets no `cacheStorage`.
- **Untrusted `metadata.regexp`.** Compiles as a Dart `RegExp` (max 500 code
  points), but must never run unbounded on the UI isolate (see
  [online-sources.md](online-sources.md#ui-architecture-and-state-invariants)).
- **`metadata.webPage`.** Only meant to be opened in a WebView; the app never
  fetches this URL itself. `parseManifest` refuses a bad value. The page is
  shown by
  [the web page screen](#web-page-screen).
- **No secret config format.** Every config value is plain text; `secret` or
  any unknown format fails install with `UnknownConfigFormat`.
- **Public host checks (`host_rules.dart`, `wildcard_denylist.dart`).**
  `publicHostProblem` checks the host of `metadata.webPage` and of covers:
  public DNS names only (no IPs, single-label, or local suffixes).
  `wildcardBaseDenied` names shared-hosting and country-registry suffixes, which
  are nobody's own site for the link button. The app ignores a `hosts` list an
  older manifest or catalog still carries.
- **Shared seekbar/skin asset checks (`seekbar_*.dart`, `lottie_rules.dart`, `image_header.dart`).**
  Seekbar spec, image header, and Lottie validation helpers stay under
  `lib/src/plugins/domain/package/` for skins (`readSkinPackage`, see
  [skins.md](skins.md)). Plugin zips (`readZip` / `readPackage`) inflate only
  `plugin.json`, `icon.png`, and flat `src/*.js`.
- **`PackageProblem` (`package_problem.dart`).** Sealed hierarchy covering
  manifest, zip, script, and skin asset rejections (`detail` sanitised,
  max 200 code points).
- **Zip bomb and traversal defense (`zip_reader.dart`, `package_reader.dart`).**
  `readPackage` runs in `Isolate.run` (<= 5 MiB; `readSkinZip` enforces 1 MiB
  for skins). `zip_directory_scan.dart` pre-scans the central directory before
  `archive` allocates (rejects zip64, multi-disk, > 50 entries, > 1 KiB
  name/extra/comment, trailing EOCD bytes, header mismatches, overlapping
  ranges). Every entry name rejects NUL, `\`, leading `/`, drive letters, `..`,
  symlinks, and case-insensitive duplicates (`UnsafeEntry`). Total declared size
  across all entries must be <= 5 MiB (`1 MiB` for skins). One wrapper folder is
  stripped (skipping `__MACOSX/` and `.DS_Store`, which still count toward
  name/size caps). Only `plugin.json`, `icon.png`, and flat `src/*.js` (helpers
  included) inflate for plugins. Stored/deflate only (unencrypted); deflate
  streams via `ZLibDecoder().decodeStream(..., raw: true)` into fixed-size
  `CappedOutput` (never eager `Inflate(bytes)`), checking exact size + CRC32.
  Bad icons drop silently.

## Static facts

`lib/src/plugins/domain/facts/` reads a package's own text files without running
them. `plugin_facts_provider.dart` runs it on another isolate for the install and
update screens (`HeldFacts`, compared with the installed package on an update)
and the plugin page (`InstalledFactsRow`). The facts only inform: [Cài] never
waits for them, and a package that cannot be read says so in their place.

- `jsTokens` splits a script into comments, strings, regexes and names. It is
  not a parser and never fails on broken code. Do not replace it with a regex
  over the source: `'*/*;q=0.8'` in a header reads as the start of a comment.
- `jsTokens` also says whether it is `sure`. One wrong answer to "does this `/`
  divide or start a regex" turns running code into a "comment", so it is sure
  only while every `/` stands where one answer is possible; a `/` after `}`,
  after a line end that may end a statement, `<!--`, `#!` and text that does not
  add up are not. When it is not sure, `packageFacts` also scans the raw text,
  comments included, and marks the package hard to read. When you change the
  scanner, doubt every new case you cannot prove. Measured 02/01/2027: against a
  real parser, 200,000 random programs gave no wrong answer it was sure of; none
  of the 421 scripts of `hilody-plugins` is unsure.
- `packageFacts` gives the addresses, the host API used, size, code that is hard
  to read, and comments that talk to an AI (a list of known phrases, in
  Vietnamese and English). Addresses come from strings, plain
  ones in regexes, and the `default` and option values of `config`; a name without a scheme counts only
  with a common ending, as `music.search` looks the same. `*.a.com` means the
  first part is put in while the script runs. It is slow for a large package:
  call it off the UI isolate. The number of addresses has no cap; a row of the
  card draws at most 200.
- `packageChanges` compares two packages: files, new addresses, new host API.

**The facts say what was seen, never that a package is safe.** A script can build
an address or a name while it runs (`'ht' + 'tp'`, `globalThis['fe' + 'tch']`).
Another name for the global object (`var g = globalThis; g.fetch(u)`) is missed
too, and a script's own `sleep()` or `this.emit()` is counted as the host's.
A key that does not stand right after its bracket is missed
(`var {'fetch': f} = globalThis`).
An address may also only be named, as in a `User-Agent`; it is listed all the
same, since a rule that skips some would be a place to hide.

**Keeping it up to date.** New plugins, kinds and script names need nothing. A
new global set with `define(…)` in `host_prelude.js` must be added to `PluginApi`
and `pluginApiNames`; `package_facts_test.dart` fails until it is. A new power
given another way, such as a global set from Rust or the `X-Hilody-Session`
header, is not caught by that test: add it to `packageFacts` by hand.

## Catalog, network, and SSRF policy

Code: `lib/src/plugins/domain/{catalog,net}/` and `lib/src/plugins/data/{net,repos}/`.

- **Catalog parsing (`catalog.dart`, `catalog_codec.dart`).** Body <= 1 MiB,
  <= 500 entries; relative `path`/`icon` resolve against the post-redirect URL
  and store normalized in `plugin_repos.catalog_json` (> 1 MiB fails `tooLarge`).
  Bad `sha256`/size drops the entry; duplicate slugs keep first; bad `icon`
  drops only the icon. Newer `apiVersion`, unknown `type` (including retired
  `seekbar` entries), or unsupported `features` stay
  as `CatalogEntry.needsNewerApp` (non-installable). The same catalog JSON may
  also carry a `skins` array (see [skins.md](skins.md)). `canonicalRepoUrl`
  lower-cases scheme/host, strips default port/fragment/bare `/` for repo
  identity.
- **Entries left out.** A plugin entry that breaks a rule (a reserved host
  name such as `*.example` included) is not stored or listed; a fetch logs how
  many were left out.
- **Skills (`skills/catalog_skill_parser.dart`).** The root `skills` array is
  optional; `data` is always required (`[]` for a repository of skills only). A
  wrong type or more than 500 entries drops only this section. A bad entry or a
  repeated `id` is dropped, first one kept.

  | Field | Rule (`schema` 1) |
  |---|---|
  | `id` | required, `^[a-z0-9][a-z0-9_-]{0,63}$`, unique in the catalog |
  | `schema` | required, integer >= 1 |
  | `version` | required, 1 to 1 000 000 |
  | `name` | required, 1 to 40 characters |
  | `description` | required, 1 to 1 024 characters |
  | `author` | optional, at most 80 characters |
  | `tools` | required, at most 64 names matching `[A-Za-z0-9_.:*()/-]{1,64}`; `[]` = no tools |
  | `path` | required, address of the `SKILL.md`, same address rules as other references |
  | `size` | required, 1 to 65 536 bytes |
  | `sha256` | required, 64 hex characters |

  Of an entry with `schema` above 1 the app reads only `id` and `schema`, lists
  it as needing a newer app and stores just those two. A build that learns a new
  `schema` must therefore reset `plugin_repos.refreshed_at` when it upgrades.
  Keep a catalog under 1 MiB **including the absolute addresses** the app stores
  in place of relative ones: over it, the app drops the whole `skills` array,
  only logs it, and the repository row counts no skill.
- **Address classes (`address_class.dart`, `address_rules.dart`).** DNS results
  classify as `public`, `local` (loopback, RFC 1918, CGNAT, link-local, ULA,
  site-local), `refused` (`0/8`, `::`, multicast, broadcast, reserved,
  documentation, transition), or `mixed`. IPv4-mapped IPv6 and NAT64 inherit the
  IPv4 class. `198.18.0.0/15` counts as `public` for fake-ip TUN proxies (Clash,
  mihomo, sing-box; known limit: ULA IPv6 alongside produces `mixed` and fails).
  Local-looking names resolving to public IPs are refused. Public destinations
  require `https`; user-typed local repos may use `http`. Public catalogs may
  reference only public `https`; local catalogs may reference local
  (`http`/`https`) or public `https`.
- **`HttpFetcher` (`net/fetcher.dart`).** Policies: `repo` (1 MiB),
  `package`/`link` (5 MiB), `icon` (64 KiB), `skill` (64 KiB). Fresh `HttpClient` per call,
  `findProxy` `DIRECT`, no `badCertificateCallback`. Resolves DNS once, checks
  all answers, dials pinned IPs (`pinnedConnectionFactory`), validates TLS
  SNI/cert against the original hostname. Up to 3 manual redirects
  (non-persistent); once any hop is `public`, subsequent hops stay `public`.
  Connect 10 s, total 20 s; timeout/cancel completes result first, then
  `close(force: true)`. Stops at first byte past cap. No `FetchFailure` carries
  an address or body.
- **Extra roots (`net/tls_roots.dart`).** Android only: the plugin clients
  (`PluginHttpClient`, hence script fetches, the stream proxy and covers, and
  `HttpFetcher`) trust the system roots plus DigiCert TLS RSA4096 Root G5 and
  ECC P384 Root G5, which Android 13 and older lack. Chain, host name and date
  are still checked.
- **TLS failures.** `PluginHttpFailure.tls` is a refused certificate, host name
  or protocol (a connection dropped mid-handshake stays `network`). Scripts see
  `network`; the run remembers it, so the run log says `tls`, online pages say
  the connection is not secure, and a refused stream host skips that track
  instead of pausing as offline.
- **`RepoAddressGuard` (`repos/repo_address_guard.dart`).** Stored-repo
  package/icon fetches use `effectiveAddressKind(stored, fresh)`: `public` wins
  (stored `local` resolving `public` upgrades), refresh never downgrades
  `public` to `local`, refused/unresolvable fails closed (cached 60 s on success).
- **Icons (`PluginIconCache`).** In-memory 8 MiB LRU, 64 KiB cap, PNG header
  check, 60 s failure memo, deduped in-flight; installed icons re-pass
  `iconProblem` on read.
- **Repositories (`PluginRepositories`, `RepoRefresher`).** `add` writes row,
  catalog, and `address_class` in one write (failure leaves nothing; concurrent
  adds of one address share a run). `refreshStale` refreshes never-fetched,
  failed, catalog-less, future-dated, or >= 6 h old repos (`repoRefreshMaxAge`),
  4 at once (`repoRefreshParallelism`), sharing per-repo and `refreshAll` runs;
  a failure keeps the last good catalog and stores only the error kind; a repo
  removed mid-fetch is not written back. Removing a repository deletes only its
  row; installed plugins keep `repo_url` / `repo_slug` and stop getting updates
  (`InstallFailure.repoRemoved`).
- **Refreshing by hand (`RepoRefreshFlow`, `screens/store_frame/`).** The three
  stores and the Repositories page (⟳, pull-to-refresh on mobile, a row's Retry)
  share one flow: one run at a time, a "Refreshing N repositories…" row, then a
  SnackBar from the per-repository results. With no repository the Repositories
  page only reloads the suggested list: no row, no SnackBar.
- **Suggested repositories (`SuggestedRepoList`, `suggestedReposProvider`).**
  The app names no address itself: the build passes `HILODY_SUGGESTED_REPOS`
  (`tool/build_config.json`, `--dart-define-from-file`); without a usable
  `https` one nothing is suggested or requested. The list (at most 64 KiB, 20
  usable entries, only public `https` addresses) is the kept copy in the cache
  folder first, then the network's; it is loaded again when a page that shows it
  opens and by a refresh of all repositories. A failed load keeps the list shown.
  `contains` names what a
  repository holds (`plugin`, `skin`, `skill`); unknown words are skipped and an
  entry with none is dropped. Each store suggests only its own kind, the
  Repositories page all of them. An entry is hidden once its
  address, or an address in its `coveredBy`, is added. A removed repository
  therefore shows up again; while plugins installed from a `coveredBy` address
  remain (and none from the entry's own), the entry is offered under the first
  such address in list order, so adding it updates them instead of installing
  them twice. "By Hilody" is decided by the address alone. Nothing is ever
  added by itself.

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
  `plugin_data`; reinstalling the same id revives the row with empty config. `updated_at` is monotonic `MAX(now, updated_at + 1)`. Manifests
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
  refuses package), and verify `catalogMatches` (kind, version, sha256,
  size). Holds at most 2 packages in memory (128-bit token, 10 min TTL) with an
  `InstallSnapshot`; install re-checks `sameAs`, `sameOrigin`, kind rules
  (`translate` <-> `ai-translate` only), and version order under the plugin's
  exclusive `RunGate` lease.
- **A package that differs from its entry.** `HeldPackages` and
  `SkinHeldPackages` refresh the repository and take the package once more
  before reporting it; the checks are the same both times. They do this at most
  once per repository in 5 minutes (`RetryGate`, shared by both); a refresh the
  user asks for always runs. Every request sends
  `Cache-Control: no-cache`. GitHub Raw ignores it, and a query too (it keeps a
  file 5 minutes), so right after a publish the difference can still show until
  that passes. Skills have no package download yet.
- **Updates, repair, and restore.** An update the user asks for (a row, the
  plugin page, "update all") installs whatever passes the package checks: there
  is no review step and nothing updates on its own. A tap on an update row opens
  the update screen for whoever wants to look first; a file or link package
  always opens it. `PluginUpdateAll` leaves out Free-locked streaming plugins
  and refused kind changes. The silent paths (`updateOnly`) write only an
  installed plugin, so one removed during its download stays removed. `repair`
  re-downloads repo/link packages (same version requires matching
  `package_sha256`; file installs use `repairFromFile`); a newer version is
  installed as an update.
  `pluginRestoreProvider` runs `restorer.restoreAtStartup()`
  via `watchPluginRestore` (`lib/src/screens/plugins/common/restore_trigger.dart`)
  from `StorePage` and `SettingsRootPage` (store open also calls
  `StoreOps.onOpen()` -> `refreshStale()` + `restoreMissing()`).
  The progress and cancel of an in-place update live in `UpdateDownloads`
  (not in `PluginActivity`), and a cancel is possible only before the write.
  `PluginActivity` stays unloaded until startup scan lands; `StreamingGate`
  syncs disk state via `adoptFolderState` without touching DB.
- **Android backup.** See
  [ARCHITECTURE.md](../ARCHITECTURE.md#device-id-and-android-backup-exclusions).

## Run pipeline

Code: `lib/src/plugins/{domain,data}/run/`, `lib/src/plugins/data/logs/`.
All six consumers (`ai`, `lyrics` online lookup, `lyrics` translation, `online`
search/browse/stream, `SourceLyricsPort`, and `library` song lookup) execute plugins exclusively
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
  `logInput` (default `true` for the music and lyrics searches and lyrics reads, `false` otherwise),
  `logText` (default `true`; `false` for `info.search`), `stream`
  (`StreamOptions {idle, onEvent}`), `persistStorage` (default `true`; `false`
  for `chat.reply`, `music.suggest` and `info.search`), `urgent` (priority admission, 5 s wait),
  `forPlayback` (default `false`; may use the reserved slot, 5 s wait),
  `pausesOnRateLimit` (default `true`; `false` for `music.lyrics` runs),
  and `webSession` (default `false`; `true` for every run the user starts,
  never for a run the AI makes; `run_setup.dart` refuses it for a plugin that
  uses AI).
- **`RunGate` (`run_gate.dart`).** Shared leases per `installId` for runs;
  exclusive lease around install/update/repair/remove cancels active runs'
  `changed` token (`RunCancelled(pluginChanged)`), waits up to 2 s, and reopens
  on completion. Runs waiting on admission before dispatch restart automatically
  on the new row.
- **`RunAdmission` (`run_admission.dart`).** The slots of
  non-streaming runs come with a priority FIFO for `urgent: true` waiters
  (bounded by `urgentAdmissionWait` = 5 s -> `RunBusy`). `runSlotsFor` picks
  how many from the device's RAM (`/proc/meminfo`, on iOS `hw.memsize`): 12
  (`runtimeWorkerCount`) from 5 GiB reported (phones sold as 6 GB), else 8 (also
  when unknown); the Rust side always has 12 workers. One slot is
  reserved for `forPlayback: true` runs (the `stream` link of the track being
  played; same 5 s bound): other runs hold at most 11 (or 7), and a freed slot goes to
  playback waiters first, then urgent, then normal. Streaming runs use a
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
  Per-run closure validates `install_id` and allows any `http` or `https` URL
  without user info (`judgeRequestUrl`: any host, IP and port). The transport
  (`PluginHttpClient.newSession`) sends plain `http` only to local addresses: an
  answer with none is refused, and public ones among local ones are skipped.
  Filters forbidden headers after RFC 9110 token /
  printable-ASCII+tab validation, applies per-plugin 100 ms spacing
  (`PluginLimiter`: only a positive wait leaving < 1 s triggers early `network`
  refusal), dials pinned IPs (no redirects, 10 s connect, total =
  `deadline_ms`, 4 MiB one-shot; 64 KiB refills / 16 MiB streamed), and passes
  429/503 as `ok` while setting `JobContext.rateLimitSeen`. Streaming runs bind
  one `StreamTable` per dispatch (max 2 streams), sealed on cancel and disposed
  at run end.
- **Pauses (`PluginPauses`).** In-memory per `installId`; started only by
  `PluginRunner` on `RunScriptError(kind: rateLimited)` when
  `request.pausesOnRateLimit` is true (`retryAfter` clamped 1 s..15 m, else 60 s).
- **Run log and redaction (`PluginRunLog`, `LogRedactor`).** Writes redacted
  JSONL to `<dataDir>/plugin-logs/<installId>.jsonl` (rotates `.jsonl.1` at
  512 KiB, 7 d retention, max 500 entries, > 64 KiB on isolate). Records failed
  runs, `reportRejectedOutput` (`invalidResponse`, fixed reason), and `RunOk`
  with console output; `logInput: false` suppresses `query`. `logText: false`
  drops query, console, stack, every message, request method and path (and the
  blocked host from the app log line), keeping the kind, status codes, durations
  and masked host names. Chat/streaming
  failures drop console, stack, and free-form message text (keeping status,
  error kind, optional leading `ai:<code>`) while retaining request records
  (redacted host/path). `LogRedactor` masks on a best-effort basis (`***`):
  user-typed config (>= 4 chars + URL parts + >= 8 tokens; selects and toggles
  excluded), pre/post storage (>= 8, including strings inside a stored JSON
  text, 3 levels, that have a digit and no space: a token of letters only is
  missed there), `configAppend`, sensitive headers
  (`Authorization`, `Cookie`, `Set-Cookie`, `*token*`, `*key*`; cap 256 masks,
  overflow collapses free text, hosts and paths to `…`, and `logText: false`
  runs keep no host), path segments >= 16 token chars, and non-streaming hidden
  input (`logInput` or `logText` false; >= 4 UTF-16 units). Host names are
  matched ignoring case. Short or transformed secrets can survive.
- **Contacted hosts on `RunOutcome` (`run_outcome.dart`, `plugin_http.dart`,
  `plugin_fetch_rules.dart`, `fetch_judgement.dart`, `plugin_runner.dart`).**
  Outcomes of dispatched runs (`RunOk`, `RunScriptError`, `RunFailed`,
  `RunCancelled`) carry `contactedHosts` and `hostsMore`. A host counts as
  contacted once the app starts to reach it: recorded from the transport
  (`PluginHttpClient.newSession`, wrapping the dialer passed to
  `pinnedConnectionFactory`) immediately before the first dial begins after
  URL, method/headers/body, spacing, and address checks pass, since the TLS
  handshake already names the host. A dial that then fails or is cancelled
  still counts. Requests refused before sending (blocked URL, invalid request,
  spacing wait expired, cancelled before dispatch, blocked address, or exhausted lookup/connect budget before any dial)
  are excluded, while a sent request still in flight when the run is cancelled
  or hits its outer deadline is included. The names are masked once, at the end
  of the run, by the same `LogRedactor` as the run log (so a value the run itself
  stored is hidden too when the runtime hands the storage back, which it does not
  after a timeout, out of memory or cancel), except that the words the user typed into the run are
  not hidden (one that equals a saved value still is), and hosts that then read the same are listed once; after
  mask overflow, or when the redactor cannot be built, no name is listed and
  `hostsMore` is true. `contactedHosts` keeps distinct lower-case names (without
  a final dot) in first-seen order up to its own cap
  (`JobContext.maxContactedHosts = 32`); `hostsMore` is also true once another
  distinct host is contacted past the cap. Pre-dispatch outcomes (`RunBusy`,
  `RunPaused`, `RunNeedsConfig`, `RunUnavailable`, pre-dispatch `RunCancelled`)
  leave `contactedHosts` empty and `hostsMore` false.

### Canonical `RunFault` mapping

`classifyFault(outcome, {fetchWinsOnFailed})` (`lib/src/plugins/domain/run/run_fault.dart`)
is the single cross-feature fault classifier (15 kinds, no free text, never
interpolated into logs). Clean `RunOk`, `RunCancelled`, `RunBusy`, `RunPaused`,
`RunNeedsConfig`, and `RunUnavailable` return `null` and stay in each feature's
exhaustive switch. Other module docs link here instead of repeating this table.

| `RunFaultKind` | Lyrics | Translation | Online | AI chat |
|---|---|---|---|---|
| `rateLimited` | rate limited (wait) | rate limited (pause end / wait) | `rateLimited` | rate-limit card (`retryAt`) |
| `quota` | rate limited | `quota` | `rateLimited` | by `ai:<code>` |
| `network` | network | network | `network` | network card |
| `timeout` | network | network | `timeout` | timeout card |
| `auth` | server | bad key | `authRequired` (`music.stream`) / `authFailed` (page) | by `ai:<code>` |
| `invalidOutput` | invalid | invalid response | `invalidOutput` | bad-request (fetch) / plugin error |
| `gone`, `unsupported`, `restricted`, `live` | server | server | the same kind | by `ai:<code>` |
| `blockedHost`, `notConsented` | server | server | `blockedHost` / `server` | host-not-allowed (fetch) / `ai:<code>` |
| `server`, `invalidRequest`, `internal` | server | server | `server` / `server` / `internal` | by `ai:<code>` or fetch rule |

### Extension hooks on a run

An extension reaches these through `package:hilody`
(`test/extension/fetch_exports_test.dart` pins the group):

- **Answering some `fetch` calls itself.** Override
  `pluginFetchHandlerProvider` with a handler that reads
  `baseFetchHandlerProvider` and hands every other request on to it, so cookies,
  spacing and the address rules stay the app's. A call it answers counts at
  least one send (`EngineFetchResponse.sends`).
- **Its own words for a failure.** `sourceProblemsProvider.notifier.attach`
  ties a `SourceProblem` to one song of an install, or with no `songId` to its
  search and source pages. Asking for that song again (`music.stream`, even a
  call that gives up waiting for its turn) or the next run of that page (any
  script but `music.suggest` and `music.lyrics`) drops it, and removing the
  plugin drops all of them; `detach` takes one back when what it tells of is
  over while its run stands (a song that came late). It is read only for a
  source that failed or did not answer: the busy pause notice, the row and
  player line of a busy song, the "server down" frame and band, and the failed
  line of "Tất cả". The band shows the sentence, or the short words when
  compact; only the compact one has the action, beside its retry. An action
  that answers true makes the reader run that retry. A lost
  network keeps the app's words. `only` keeps one of the app's two buttons on
  the pause notice (retry, or the next song; with no next song, retry).
- **Reading an install's `plugin.json`.** `installedManifestProvider` gives the
  checked manifest, the stored text (blocks the app does not know included) and
  the config a run would get.
- **Serving a stream from this device.** `LoopbackListener` with `ProxyToken`,
  `ProxyLimits` and a `RouteHandler`: a request is `GET`/`HEAD` on
  `127.0.0.1:<port>/<token>/...` with no query, and the server binds again on
  its last port when it dies.
- **A third chip for its own sources.** Override `sourceGroupProvider` with a
  label and the install ids, each with the address shown for it in "where to
  search" (null: the plugin's site): the Plugin sheet and "where to search" list
  those under that chip instead of "Nguồn nhạc" (filtering by name in "where to
  search" still lists every place).
- **A block on a plugin's page, a frame before install.**
  `pluginPageSlotProvider` (by install id) gives a widget shown under the head
  card of the plugin page. `pluginInstallNoteProvider` reads the text of the
  package's `plugin.json` and gives the title and message of an info frame on
  the install screen (not on an update). Both give nothing by default.

## Free rule and `RemoteSources`

Free limits count plugins by slot (`FreeSlot` in
`lib/src/plugins/domain/install/free_rule.dart`): music sources, lyrics,
translation (`translate` and `ai-translate` together), metadata and AI chat.
The store and the install screen read the numbers for their texts from
`freePluginLimitsProvider`; so do the install gate and the store list, except
for music, where they use `freeStreamingLimit`. Today only the music source slot
has a number; the other four have none yet, so they are not limited. Skins and
skills never count, nor do web search plugins (`freeSlotOf` is null).

For those four, `kindInstallAllowed` lets a package be written with Pro, when
the plugin is already installed (update, repair, restore), when the slot has no
number, or while the installed count is under it. Nothing is ever locked, and
a removed plugin takes no slot. The music source rule is different:

`streamingSlotHolders` / `lockedStreamingIds` / `streamingInstallAllowed`
(same file) define the music source limit (`freeStreamingLimit = 2`) checked
against
`proFeatureStatusProvider(ProFeature('plugins.multi-streaming'))`.

Without Pro, at most 2 live streaming installs hold active slots in priority
order: (1) recently used live installs with a present folder (`plugins.streamingSlot`,
JSON list of up to 8 install ids newest-first, managed by
`streamingSlotPreferenceProvider`), (2) other live installs with a present
folder oldest-first, (3) live installs missing their folder oldest-first (so
deleting a folder never bypasses the cap). `StreamingGate` enforces this on
every streaming write (install, revive, update, repair, restore); existing slot
holders may still update or repair.

Only **playing** sources count. A streaming plugin without `music.stream` is
view only: it takes no slot, is never locked, and installs at any count. An
update that adds `music.stream` passes the gate like a new install. Every caller of
the rule filters with the plugin row getter `takesMusicSlot`
(`watchStreaming` answers the same in SQL, the sources list through
`SourceEntry.playsMusic`); a stored manifest that cannot be read still counts.
The store reads the same from the `scripts` of a catalog entry (an older entry
from its `browse-only` feature).
An update that drops `music.stream` from a playing source is refused
(`InstallFailure.kindChange`), so its saved songs keep playing; the user removes
the plugin to install the new package. A row whose manifest cannot be read can
still be replaced.

Screens for a view-only source: the sources sheet adds "view only" to its row
and to the Free line; the plugin page says "View only" instead of "Search
music", without radio or track cache; the install screen says song titles and
artists are sent to the playing sources; removal does not say songs are kept.

`remoteSourcesProvider` (`lib/src/plugins/state/remote_sources_provider.dart`,
app-lifetime `Provider<RemoteSources>`) evaluates `stateOf(RemoteTrackInfo?)`
(`available`, `removed`, `locked`) from `PluginRows.watchStreaming()`, Pro
status, `plugins.streamingSlot`, and `PluginActivity.missing` (nothing is
locked before startup scan lands; initial/error state is `RemoteSources.unknown`).
`pluginSourceAccount` (`plugin_row_types.dart`) is the sole builder of
`install:<installed_at>`.

## Screens and state boundaries

Routes (`lib/src/screens/plugins/plugin_routes.dart`, `PluginPaths`):
`/settings/plugins` (`?kind=lyrics|translate|streaming|metadata|aiChat|web` pre-fills first
`#tag` via `storeSearchForKind`; unknown kinds such as `seekbar` are ignored),
`/settings/plugins/repositories` (`RepositoriesPage`, shared with Cửa hàng skin
at `/settings/skins/repositories` and Cửa hàng skill at
`/settings/ai/skills/store/repositories`), `/settings/plugins/p/:installId`
(`PluginPage`, `?section=config` via `pluginPageLocation`),
`/settings/plugins/p/:installId/logs` (`PluginLogsPage`).

`PluginPage` blocks, in order: head card (no use row: each job picks its plugin
in its own Settings page), update and error bands, "Chi tiết" (the manifest
description behind the title's ⓘ, the "coming soon" rows, "Mở trong app"),
"Plugin này làm được" (`abilities_block.dart`: one read-only row per role,
derived from `scripts`, `regexp`, `lyrics` and `romanize` of the manifest;
hidden when the manifest no longer parses), the plugin's settings, Kết nối,
Dữ liệu (trash buttons that ask first, off when there is nothing; the Cookie
row of the plugin's site, see Web page screen).

State seams (widgets never import `plugins/data/`; state providers map DB
errors to `AsyncError` with one type-only log line via `joinAsync` /
`asyncFailure`):

- `storeOpsProvider`, `storeActionsProvider`, `installOpsProvider`,
  `configOpsProvider`, `storeViewProvider`, `pluginPageProvider`,
  `configFormProvider`, `pluginLogEntriesProvider` / `pluginLogOpsProvider`.
- Store frame (`StorePage` on `lib/src/screens/store_frame/store_frame.dart`):
  uses `KPage.slivers` and `KStore*` widgets (`KStoreSection`,
  `KStoreFilterBody`, `KStoreRefreshingRow`, `KStoreNoMatch`) shared with
  `SkinStorePage`.
- Store search and filter (`store_search.dart`, `store_filter.dart`,
  `store_filter_body.dart`): parses `#` kind tags (`lyrics`, `translate`,
  `streaming`, `metadata`, `aiChat`, `web`; `#seekbar`/`#seek` are plain words) ANDed with
  `StoreFilter`. `StoreFilter.kinds` defaults to `{}` ("Tất cả"), rendered as
  the first chip in `Lọc › Loại` followed by the 6 `StoreKindGroup` chips
  covering all 7 `PluginKind` values (`translate` and `aiTranslate` grouped
  together). While `webPluginsUsableProvider` is false the web chip is left out
  and the store lists a web plugin only once installed. Unknown kinds (`kind == null`, `needsNewerApp`) count only while
  "Tất cả" is selected and no `#tag` is typed (`storeKindVisible`).
- `RemovePluginDetails` (`remove/remove_plugin_dialog.dart`) shows deleted vs
  retained data per kind.
- `ConfigCommit` (`config/config_commit.dart`) serializes per-field writes,
  drops superseded pending values, clears overrides equal to defaults, and
  survives editor dispose (`KFieldRows` also commits on dispose).

## Web page screen

A plugin with `metadata.webPage` has the row "Mở trong app" on its page
(`details_block.dart`), only where `webViewSupportedProvider` is true.
`openPluginWebPage` hands the address to `WebPageHost`
(`lib/src/screens/plugins/web/`), which the app shell lays over both layouts in
a `KMorphSheet`: not a route, so the pages behind stay as they are and a change
of layout keeps the page. It runs one `WebViewSession`
([platform](platform.md)). Invariants:

- **Minimise** (the phone layout, `canMinimise`; the shell decides, screens do
  not read the width): a pull down on the top bar, ⋮ › Thu nhỏ, 🧩 and a route
  change behind the page shrink it into a round button in the dock
  (`shell/ui/minimised_button.dart`). The host reports the page to the shell
  through `onChanged`. The session stays; the page is paused once it has
  shrunk and runs again as soon as it starts to open. Dialogs and downloads of
  the page are asked only while it is open or a new page first slides up, else
  refused. While minimised, Back ignores it, and no route is popped on its
  behalf. A render process that dies then ends the session but
  keeps the button ("Chạm để tải lại"): opening it loads the address in a new
  session. From 1200 dp there is no button: 🧩, a route change and a pull close
  the page, and an already minimised one stays until the window is narrow again.
- **The button** shows the page's name beside it for two seconds after the page
  has shrunk (not with animations off or a screen reader). A tap opens the
  page. A hold, the semantics action "Xem thẻ" and Shift+F10 / the Menu key open
  a card over the app (`minimised_cards.dart`): a tap on it opens the page; ✕,
  a swipe or a flick closes it, without asking. The AI chat is the other kind
  of thing in that button ([ai-ui](ai-ui.md)): with both there, a tap fans the
  two icons out and the hold still opens the cards. The cards leave by
  themselves when nothing is left, the fan when fewer than two are or another
  route comes over it, and both when the window changes size.
- **One way out.** ✕, Back, a dead render process of an open page and a removed
  plugin (and, without a button, a pull down, 🧩 and a route change) all go
  through `_leave`: the page slides away, then
  `session.close()` runs, and only then does it leave the tree
  (the slide is waited for one second at most: under an
  opaque route it has no ticker).
- **App exit.** Back at Home closes the page before `SystemNavigator.pop`: the
  engine can outlive the screen, the WebView cannot. The host also closes it on
  `AppLifecycleState.detached` (the activity is gone, any layout; a screen
  turned off is not that).
- **One page.** Asking for another one closes the page first; a page that is
  leaving, or whose data is being removed, is waited for.
- **Back** closes a dialog or menu, then stops editing the address, then goes
  back in the page, then closes it. What is behind gives Back up by checking
  `TickerMode` ([shell and navigation](shell-and-navigation.md)).
- **A pull** does nothing while the address is edited; one that starts hides
  the keyboard.
- **Chrome.** ✕ · address · ⋮ on top (reload or stop, minimise, copy link,
  clear website data). At the foot a floating pill (`web_page_pill.dart`):
  back, forward, share, 🧩, open in the browser; a button with nothing to do is
  dimmed, and ⋮ and the whole pill while the website data goes. It is the
  `bottomNavigationBar` with `extendBody`: the page runs under it and ends at
  the system bar or the keyboard, a toast sits above it, and a touch beside it
  reaches the page.
- **Folding.** A finger going up 6 dp on the page folds the top bar to a 28 dp
  line with the host and slides the pill away; going down, a tap on the line, a
  new load, an error, the keyboard and opening from the button bring both back
  (`web_page_fold.dart`). It follows the finger, not the scroll position: the
  engine reports no scroll of an inner frame. Nothing folds while the address is
  edited, over an error, with the keyboard up or with a screen reader's
  navigation. The page is never laid out again:
  it keeps the size it has under the folded bar and is moved down, and cut at
  the system bar, while the bar is in full.
- **🧩** asks `linkTargetsProvider` once the committed address has stayed
  300 ms. With a button, `openOnlineLink` is called and the page shrinks over
  it; without one the page is closed first.
- **Clearing website data** closes the session, removes every site's data and
  opens a new session on the same address.
- **Page dialogs** are drawn by the app; from the third one in a page the user
  can block the rest.

The same plugin's "Dữ liệu" block has the row **Cookie** (site and count, only
where there is a WebView). It opens `cookie_dialog.dart`: every cookie of
`webPage` as one `name=value; …` text. Rules in
`lib/src/platform/domain/web_cookies.dart`:

- **Values never leave the box:** not in the row, a log, an error or a message.
- **Save compares name by name.** Untouched names are not written; a changed
  cookie keeps its domain, path, expiry, `Secure`, `HttpOnly`, `SameSite` and,
  on Android, every other attribute (such as `Partitioned`); a
  new one is host only, `/`, `Secure`, for a year; a missing one is deleted.
- **An old Android WebView reports no attributes.** A delete then tries the host
  and every parent domain, and a changed cookie is written as a new one.
- **Read back.** A wrong domain deletes nothing and says nothing, so after Save
  or Clear all the jar is read again and a difference is shown in the box.
- **Clear all** (also an emptied box, after the same question; offered with no
  cookie too, a site may keep localStorage only) removes, on
  Android, everything the WebView keeps for the registrable domain of `webPage`
  (`youtube.com` for `music.youtube.com`: cookies, storage, caches). On iOS it
  removes the cookies of the host and the localStorage of the registrable
  domain. A WebView that cannot remove one site's data loses the cookies only,
  and the box says that not everything changed.

### Signed-in requests

The "Chi tiết" switch (`details_block.dart`) stores, per install id,
`(installedAt, host of webPage, device id)` in the setting `plugins.webSession`
(`state/web_session_provider.dart`). It counts only on the device that switched
it on: a restore or a move to a new phone brings the settings but not the id
(`dataDir/device_id` is left out of Android backups and transfers by the backup
rules, and of iOS ones by `excludeFromBackup`), so the switch is off again. So is
one saved before the id was recorded. The plugin-facing contract is in
[plugin-host-api.md](plugin-host-api.md#signed-in-requests). Five guards:

1. The user turns it on, for that plugin. Off by default.
2. The permission holds for that install and that host only: a reinstall or an
   update declaring another `webPage` loses it (`grantedSessionHost`).
3. The script asks on each request; an ordinary request never carries a cookie.
4. `judgeFetch`: `GET`, `https`, 443, exactly that host; redirects are not
   followed. Cookies are read per request URL (`readSiteCookies`).
5. The script never sees them: its `cookie` header is replaced, `set-cookie` is
   removed, and each cookie is masked in the run log.

It is turned off by "Clear all" in the Cookie box (every plugin whose host has
the same last two labels, a stand-in for the registrable domain), by
clearing website data (every plugin), by an update or repair that declares
another `webPage` host, and for a plugin whose package folder
went missing (restore), since the copy brought back may be newer. A permission
taken back is flushed to disk at once and also stops a run already going: the
handler asks again before and after it reads the cookies. A plugin can
still read a signed-in page and send what it read elsewhere, and can keep it in
its own storage, which later runs (AI ones included) can read.

## Fixture maintenance

`test/plugins/fixtures/manifests/` holds 44 frozen `<type>__<slug>.json`
manifests (skin fixtures live separately in `test/plugins/fixtures/skins/`).
`test/plugins/domain/manifest_corpus_test.dart` verifies every manifest parses
and all 13 frozen streaming manifests retain their 10 contract script keys +
`tab`. To refresh from `hilody-plugins`: copy `src/<type>/<slug>/plugin.json`
files, update commit hash in `test/plugins/fixtures/manifests/README.md` and
counts in `manifest_corpus_test.dart`, then run
`flutter test test/plugins/domain/manifest_corpus_test.dart` (and optionally
`compat_repo.rs`, see [plugin-runtime.md](plugin-runtime.md#tests-and-compat_repo)).
