# Plugin host API

Public contract for Hilody plugin authors covering manifest structure, the
QuickJS execution environment, runtime limits, host globals, per-kind script
contracts (`lyrics`, `translate`, `ai-translate`, `streaming`, `ai-chat`), and
declarative `seekbar` packages.
For Rust runtime and FFI internals see [plugin-runtime.md](plugin-runtime.md);
for Dart package validation, installation, network policy, and runner details
see [plugins.md](plugins.md).

Every script call runs in a fresh QuickJS engine; globals do not survive
between calls. Seekbar plugins carry no JavaScript; only [Manifest](#manifest)
and [Seekbar plugins](#seekbar-plugins) apply to them.

## Script contract

The entry file and every file loaded via `load()` execute as classic global
scripts in one shared sloppy-mode scope. There is no module system (`import`,
`export`, dynamic `import()`, and `require` are absent). All host calls are
synchronous; promises can be constructed but are never settled because nothing
drives the microtask job queue.

After evaluating the entry script, the host calls global `execute(input)` once
with the parsed JSON input (any JSON value). `execute` must return a value
created by the frozen, non-writable `Response` global:

| Call | Outcome |
|---|---|
| `Response.success(data)` | Success; `data` serialised with `JSON.stringify(data)` (`null` for `undefined`) |
| `Response.error(message, {kind, retryAfterSec})` | Script error; `message` cut at 1000 characters; `retryAfterSec` kept if finite `>= 0` (floored, capped at `2^32 - 1`) |

`kind` is one of eight values (any other or omitted value becomes `server`):

| `kind` | Meaning |
|---|---|
| `rateLimited` | Service asked to slow down (pauses the plugin unless noted; honour `retryAfterSec`) |
| `invalidResponse` | Upstream answer did not match what the script expected |
| `server` | Service failure or unspecified error |
| `auth` | API key, token, or login refused |
| `quota` | Account quota or plan limit exhausted |
| `unavailable` | Item removed or geo-blocked for this user |
| `network` | Network failure observed by the script |
| `unsupported` | Content this plugin cannot serve (e.g. livestream) |

Returning anything else (a Promise, `undefined`, a forged object), omitting
`execute`, or throwing an uncaught exception fails the run as an
`invalidResponse` script error (`execute must return Response.success or Response.error`).

### `load(name)`

`load('util.js')` evaluates another file from the package's `src/` folder in
the same global scope, at most once per call (the entry file counts as already
loaded). `name` must match `^[A-Za-z0-9_.-]+\.js$` and exist in `src/`, or
`load` throws a catchable `Error`.

`load('crypto.js')` loads the bundled CryptoJS 4.2.0 (`CryptoJS`: AES ECB/CBC
with PKCS7, MD5, SHA1/256/512, HMAC, `enc.Base64`, `enc.Hex`, `enc.Utf8`); a
package file named `crypto.js` is ignored. There is no CSPRNG in the runtime,
so calls requiring a random salt or IV (passphrase-based `AES.encrypt`) throw;
pass explicit key and IV bytes.

## Limits

Values are pinned in `rust/crates/hilody_plugin_runtime/src/limits.rs`:

| Limit | Value | When hit |
|---|---|---|
| JS heap | 32 MiB (`MEMORY_LIMIT_BYTES`) | Run ends `Memory` |
| JS stack | 1 MiB (`SCRIPT_STACK_BYTES`) | Run ends `Stack` |
| Wall time (normal run) | 15 s default (`DEFAULT_WALL_TIME`), max 90 s (`MAX_WALL_TIME`), counted from worker start | Run ends `Timeout` |
| Output JSON | 2 MiB (`MAX_OUTPUT_BYTES`) | Run ends `OutputTooLarge` |
| Error message / stack | 1000 chars / 16 KiB | Truncated |
| `fetch` request body | 1 MiB (`MAX_FETCH_REQUEST_BODY_BYTES`) | Throws `InvalidRequestError` |
| HTTP sends per call (retries included) | 10 (`MAX_FETCH_SENDS`) | Throws `TooManyRequestsError` |
| Unread `fetch` bodies + parsed `Html` docs | 16 MiB shared (`RUST_BYTE_BUDGET`) | Throws `RangeError`; run ends `Memory` |
| `Html.parse` input | 4 MiB UTF-8 (`MAX_HTML_INPUT_BYTES`) | Throws `RangeError` |
| `localStorage` | 64 KiB keys + values UTF-8 (`STORAGE_QUOTA_BYTES`) | Throws `QuotaExceededError` |
| Console output | 500 chars/line, 50 lines/call | Cut; line 50 is `... N lines dropped` |

Timeouts and cancels raise an uncatchable interrupt (`try { while (true) {} } catch (e) {}` still stops; cancel latency is ~100 ms with 50 ms polling).

## Host API

Globals besides `Response` and `load` are ordinary writable properties. All
strings passed into host APIs must be well-formed Unicode (no lone UTF-16
surrogates), or the call throws `TypeError` (console logging repairs lone
surrogates instead).

### `fetch(url, options?)`

Synchronous HTTP call. `options`:

- `method`: `'GET'` (default) or `'POST'`, case-insensitive (anything else throws `TypeError`).
- `headers`: plain object of string pairs. `User-Agent` is allowed; `Accept-Encoding`, `Host`, `Connection`, `Content-Length`, `Transfer-Encoding`, `TE`, `Upgrade`, `Keep-Alive`, `Trailer`, `Expect`, and `Proxy-*` are silently dropped; invalid names/values throw `InvalidRequestError`.
- `body`: string (sent as UTF-8) or object (JSON-encoded with `content-type: application/json` unless `content-type` is already set). Bodies over 1 MiB throw `InvalidRequestError` before reaching the host.
- `queries`: object appended to `url` percent-encoded (`undefined` and `null` skipped).
- `timeout`: milliseconds, clamped to remaining call wall time (invalid values ignored).

**Observable host rules.**

- URLs must be `https` with no userinfo, no explicit port, and no IP literal,
  targeting a host declared in `metadata.hosts` and consented by the user.
  Exception: a URL saved by the user in a `format: url` config field (not a
  manifest default) is allowed with its port.
- Names resolving to private, loopback, link-local, or mixed addresses are
  refused (`BlockedHostError`).
- Redirects are never followed automatically: 3xx responses are returned to the
  script, which may `fetch` the `location` header as a new checked request.
- Responses larger than 4 MiB throw `InvalidResponseError`.
- HTTP error statuses (404, 429, 503, etc.) are returned as normal response
  objects; the host neither retries nor auto-pauses on 429/503 unless the
  script returns `Response.error(..., {kind: 'rateLimited'})` (or the host
  reports a `RateLimited` outcome).
- Requests from the same plugin start at least 100 ms apart; spacing wait
  counts against `deadline_ms`. Each request gets remaining wall time (capped
  at 90 s in streaming runs), with a 10 s connect timeout and no shorter total
  cap.
- Unsent requests that fail (spacing wait, no time left, DNS failure) still
  consume one send of the 10-send cap (`max_sends`).

On success `fetch` returns a frozen object `{status, ok (200-299), url, headers, header(name), text(charset?), json(), base64()}`:

- Header names are lower-cased with repeated values joined by `, `; `header(name)` is case-insensitive and returns `null` when absent.
- There is no cookie jar: `res.header('set-cookie')` returns the raw header; scripts store tokens/cookies in `localStorage` and pass `Cookie` explicitly.
- `text(charset?)` decodes with the given `encoding_rs` label (`utf-8`, `gbk`, `gb18030`, `big5`, `shift-jis`, `euc-kr`, ...; unknown label throws `RangeError`), else `content-type` `charset`, else UTF-8 (invalid bytes become U+FFFD). `json()` calls `JSON.parse(text())`.
- A body is read once and cached; reading `base64()` after `text()`/`json()` (or vice versa) throws `Error`.

Failed calls throw an `Error` with a specific `name` (fixed message text, never
containing URL, headers, body, or `localConfig` values):

| `error.name` | Meaning |
|---|---|
| `NetworkError` | Connection, TLS, or timeout failure |
| `BlockedHostError` | Host not allowlisted, non-`https`, or resolved to private/local IP |
| `NotConsentedError` | User has not granted network consent for this plugin |
| `AbortError` | Run cancelled; run ends `Cancelled` even if caught |
| `InvalidRequestError` | Request rejected or body > 1 MiB |
| `InvalidResponseError` | Response rejected (e.g. body > 4 MiB) |
| `RateLimitedError` | Rate-limited outcome; exposes `retryAfterSec` if known |
| `TooManyRequestsError` | 10-send call budget exhausted; nothing sent |

**Sticky failure.** The runtime records the first failing `fetch` of a run even
if the script catches the error and returns an empty `Response.success(...)`.
Consumers treat an empty or rejected result combined with a sticky fetch
failure as a failure rather than caching "no results".

**Memory.** Unread response bodies count against the shared 16 MiB Rust byte
budget; exceeding it throws `RangeError` and ends the run `Memory` even if
caught.

### `sleep(ms)`

Blocks the script thread for `ms` milliseconds (negative or non-number counts
as 0). Counts toward wall time and stops on cancel.

### `localConfig.getItem(key)`

Returns the user's configured value for `key` (or `null` when unset) as its
typed JSON value (string, number, boolean, array, object). Read-only; each call
returns a fresh copy. Runtime error messages and logs never include config
values.

### `localStorage`

Per-install string key-value store: `getItem(key)` (string or `null`),
`setItem(key, value)` (coerced to strings), `removeItem(key)`, `clear()`. Quota
is 64 KiB UTF-8 across keys and values (`setItem` over quota throws
`QuotaExceededError` leaving state unchanged). Changes persist only when the
run finishes `Ok` or `ScriptError` (and only when the caller enables
persistence; `ai-chat` and `autocomplete` runs never read or persist storage).
If two runs of one plugin overlap, last writer wins.

### `console` and `Log`

`console.log/info/warn/error/debug` and `Log.log` format arguments joined by a
space (`JSON.stringify` for plain objects, `String(error)` for `Error`). Lines
are cut at 500 characters; up to 50 lines are kept per call (line 50 becomes
`... N lines dropped`). Never log secrets, credentials, or user song metadata.

### `Html.parse(text)`

Parses `text` using HTML5 browser parsing rules (fragments are wrapped in
`<html><head></head><body>`) and returns the `<html>` `Element`. `Element` and
`Elements` cannot be constructed with `new`.

`Element` methods:

| Method | Behaviour |
|---|---|
| `select(css)` | Returns `Elements` of matching descendants (excluding self) in document order |
| `selectFirst(css)` | First matching descendant `Element` or `null` |
| `text()` | Normalised text content (see below) |
| `html()` / `outerHtml()` | Inner / outer serialized HTML; > 4 MiB throws `RangeError` and ends `Memory` |
| `attr(name)` | Attribute value or `""`; tries exact name first (SVG `viewBox`), then lower-case; local names only (use `href` for `xlink:href`) |
| `tagName()` | Parser tag name (lower-case HTML, camelCase SVG such as `foreignObject`) |

`Elements` methods: `size()`, `get(i)` (`null` out of range), `first()`,
`last()`, `text()` (elements' `text()` joined with `\n`), `attr(name)` (first
element's attribute or `""`), `map(fn)` (`fn(el, index)`), `forEach(fn)`,
`toArray()`. `get`, `first`, `last`, and `toArray` create fresh `Element`
wrappers on each call (compare content, not object identity).

`text()` collapses HTML whitespace runs to one space, converts `<br>` to `\n`,
breaks lines around `<p>`, `<div>`, `<pre>`, `<li>`, `<h1>`-`<h6>`, `<tr>`,
`<table>`, `<section>`, `<article>`, `<blockquote>`, `<header>`, and
`<footer>`, separates `<td>`/`<th>` cells with one space, preserves whitespace
and line breaks inside `<pre>`, caps consecutive blank lines outside `<pre>` to
one, trims leading/trailing line breaks, preserves non-breaking spaces, and
ignores comments, `<script>`, `<style>`, `<template>`, and `<noscript>`.

CSS selectors support type, class, id, attribute, combinators, `:not`, `:is`,
`:has`, `:nth-child`, etc. Interactive state pseudo-classes (`:hover`, `:focus`,
`:checked`), nested `:has`, syntax errors, or selectors > 1024 bytes throw
`SyntaxError` (selector snippet cut to 80 bytes).

| `Html` limit | Value | When hit |
|---|---|---|
| Input text | 4 MiB UTF-8 | `RangeError` |
| Documents per call | 8 (refused parse uses no slot) | `RangeError` |
| Nodes per document | 200 000 | `RangeError`, run ends `Memory` even if caught |
| Element nesting depth | 512 (`<html>` is 1) | `RangeError` (call may continue) |
| Shared Rust byte budget | 160 B/node + input + created attributes (incl. clones) vs 16 MiB | `RangeError`, run ends `Memory` |
| Selector length | 1024 bytes | `SyntaxError` |
| Serialised HTML | 4 MiB | `RangeError`, run ends `Memory` |

## Streaming runs

Opt-in runtime mode used by `ai-chat` (never by `lyrics`, `translate`, or
`streaming` audio plugins). Additional limits (`limits.rs`):

| Limit | Value | When hit |
|---|---|---|
| Streaming worker | 1 thread, no queue | Concurrent run ends `Busy` |
| Wall time | Up to 300 s (`MAX_STREAM_WALL_TIME`) | Run ends `Timeout` |
| Stream read idle timeout | Default 60 s, clamped 1-90 s | Throws `NetworkError` |
| Single host wait grace | 10% of wait, clamped 1-9 s (`MIN_OP_GRACE`..`MAX_OP_GRACE`) | Throws `NetworkError`, consumes remaining sends |
| `emit` event / total | 64 KiB / 8 MiB JSON | Throws `RangeError` |
| `emit` rate | 100 events/s after burst of 50 | `emit` blocks (cancel/deadline aware) |
| Open/unclosed streams | 2 (`MAX_OPEN_STREAMS`) | Throws `TooManyStreamsError` |
| Stream body / single read | 16 MiB raw / 64 KiB max chunk | `InvalidResponseError` (stream closed) |
| `readLine()` / stream `text()` | 1 MiB / 4 MiB UTF-8 | `RangeError` (stream closed) |

**Streamed `fetch`.** `fetch(url, {..., stream: true})` returns once headers
arrive with a frozen object exposing `status`, `ok`, `url`, `headers`,
`header(name)` plus blocking UTF-8 (BOM-stripped) readers: `readLine()` (next
line without `\n`, `\r\n`, or `\r`; `null` at EOF), `read()` (next non-empty
text chunk or `null`), `text()` (remaining body), and `close()` (idempotent).
A read with no bytes before idle timeout throws `NetworkError`. After any
error, limit, or `close()`, the stream is dead and future reads return `null`;
a dead stream occupies one of the 2 slots until the host confirms close. Open
counts as 1 HTTP send; reads and closes count 0. Outside streaming runs,
`stream: true` is ignored.

**`emit(value)`.** Present only in streaming runs (`typeof emit === 'undefined'`
otherwise). Serialises `value` with `JSON.stringify` (rejecting non-serialisable
values and lone surrogates in keys or strings with `TypeError`) and delivers
the event immediately. Payloads never appear in runtime error messages or logs.

## Manifest

Every package contains a UTF-8 `plugin.json` (leading BOM stripped; max 64 KiB)
validated by `lib/src/plugins/domain/package/manifest_parser.dart` and related
parsers. Unknown top-level/metadata keys are ignored and preserved in the raw
stored `plugin.json`.

### Top-level and `metadata`

| Field | Rule |
|---|---|
| `metadata.apiVersion` | Required integer `1` (`> 1` rejected as `NeedsNewerApp`) |
| `metadata.type` | Required: `lyrics`, `translate`, `ai-translate`, `streaming`, `ai-chat`, or `seekbar` |
| `metadata.name` | Required cleaned string, 1-80 code points |
| `metadata.version` | Required integer `1..2147483647` |
| `metadata.hosts` | Required 1-20 public DNS names for non-seekbar kinds (trimmed, lower-cased, deduplicated; no IP, single-label, or local suffixes). `*.` single-label wildcards allowed **only** on `streaming` (max 10 wildcards, denied on shared-hosting suffixes/public registries). For `seekbar`: must be absent or `[]` |
| `metadata.author` | Optional cleaned string, max 80 code points |
| `metadata.description` | Optional cleaned string, max 500 code points (newlines kept) |
| `metadata` › `languages` | Optional list (max 50 entries, max 20 kept): ISO 639-1/639-3 codes, BCP 47 subtags, or common English names; `*`/`all`/`any` or invalid/empty list means global. Never invalidates a manifest |
| `metadata.regexp` | Optional Dart `RegExp` string, max 500 code points (used by `streaming` `resolve`) |
| `metadata.license` | Required for `seekbar` (1-64 code points); ignored on other kinds |
| `script` | Required object (max 50 entries) mapping key `^[A-Za-z0-9_.-]{1,64}$` to file `^[A-Za-z0-9_.-]{1,100}\.js$` under `src/` for all non-seekbar kinds. Must be absent on `seekbar`. Required keys: `lyrics` (`search`, `lyrics`), `translate`/`ai-translate` (`translate`), `streaming` (`search`, `stream`), `ai-chat` (`chat`) |
| `translate` | Required on `translate` and `ai-translate`; ignored on other kinds |
| `chat` | Required on `ai-chat`; refused on every other kind |
| `seekbar` | Required on `seekbar`; refused on every other kind |
| `config` | Optional object (max 20 fields) on non-seekbar kinds; must be absent or empty (`{}`/`[]`) on `seekbar` |

In `hilody-plugins`, each plugin lives in `src/<type>/<slug>/` where `<type>`
must equal `metadata.type`; `tools/build.py` zips packages into
`dist/<slug>/plugin.zip`, copies optional `icon.png` (max 64 KiB, max 256x256),
writes `plugins.json`, and tags seekbar plugins with a Lottie thumb with
`features: ["seekbar.lottie"]`.

### `config` schema

Keys match `^[A-Za-z0-9_]{1,40}$` (max 20 fields, manifest order preserved).
Common attributes: `mode` (required), `title` (required, 1-80 code points),
`subtitle` (optional, max 300 code points, newlines kept), `required` (optional
bool, default `false`; ignored on `toggle`), `default` (optional, must pass the
field's value rules). There is **no `secret` format**: unknown formats fail
install. Attributes not applying to a mode/format are ignored, except `custom`
which is rejected outside `select`.

| `mode` | `format` (default first) | Mode-specific attributes and defaults |
|---|---|---|
| `input` | `text`, `multiline`, `number`, `integer`, `url` | `text`/`multiline`: `minLength` (`0..2000`), `maxLength` (`1..2000`), `rows` (`1..10`, `multiline` only). `text`/`url`: `placeholder` (max 200). `number`/`integer`: finite `min`, `max`, `step > 0` (`integer` requires safe JS ints `±9007199254740991`; `number` default accepts decimal string). Value cap: 2000 code points |
| `select` | `single`, `multiple` | `options`: array of 1-50 `{value (1-200, unique), title (1-80), subtitle? (max 300)}` (may be empty/omitted only when `single` + `custom: true`). `custom`: bool (`single` only). `multiple`: `minItems` (`0..options.length`), `maxItems` (`1..options.length`). `default`: `String` (`single`) or `String[]` (`multiple`) |
| `toggle` | *(none; `format` rejected)* | `default`: bool |
| `list` | `text`, `number`, `integer`, `url` | `placeholder` (max 200), `minItems` (`0..50`), `maxItems` (`1..50`). `default`: typed array |
| `map` | `text` | `maxItems` (`1..50`). Keys max 100 code points, values max 2000 code points. `default`: `Record<string, string>` |

## Lyrics scripts

Type `lyrics` declares `script.search` and `script.lyrics`. Both run with a
30 s wall time (plus request spacing).

**`search`.** Input for automatic lookup:
`{title, artist, artists, album, durationMs}` (missing tags are `null`,
`artists` is `string[] | null`, `durationMs` is ms; file paths/uids are never
sent). Input for user text search: `{text}`. Output: JSON array of up to 20
objects `{id, title, artist, album?, durationMs?, lyrics?}`:

- `id`: non-empty string, max 256 code points, no control chars (repeated ids drop later items).
- `title`, `artist`: required non-empty strings (max label length); `album` optional string.
- `durationMs`: integer `> 0` (values `>= 24 h` ignored).
- `lyrics`: optional inline string, max 1 MiB (avoids a second `lyrics` call).
- Invalid items are dropped individually; a non-empty array with 0 valid items is rejected.

**`lyrics`.** Input: bare JSON string (the chosen `id`, **not** an object).
Output: `null` (no lyrics), `{instrumental: true}` (wins over text), or
`{data, type?}` with `data` string <= 1 MiB and optional `type` `'lrc'` or
`'txt'` (omitted/other auto-detects timed LRC; blank or header-only LRC reads
as `null`).

**Error folding.** Lyrics consumers fold `auth`, `unavailable`, and
`unsupported` into server error, `quota` into rate limit, and `network` into
network error. An empty result paired with a sticky fetch failure is treated as
a failure, never cached as "no lyrics".

## Translate scripts

Types `translate` and `ai-translate` declare `script.translate` and a required
`translate` manifest block:

```json
"translate": {
  "languages": ["en", "vi", "ja", "zh-Hans"],
  "maxLines": 50,
  "maxChars": 4000,
  "timeoutSec": 45
}
```

- `languages`: required array of 1-200 strings; codes outside the host's 41
  supported ISO 639-1 codes + `zh-Hans`/`zh-Hant` and duplicates are dropped,
  and at least 1 valid code must remain.
- `maxLines`: optional int `10..200`, default `50`.
- `maxChars`: optional int `1000..20000`, default `4000`.
- `timeoutSec`: optional int `1..600`, default `15`, clamped to host cap `90`.

**Additional `ai-translate` manifest rules.** `config` must declare:
- `model`: `select` (`single`) with `options` and/or `custom: true` (if `custom: true`, `required: true` is mandatory);
- `style`: `select` (`single`) with `options` and/or `custom: true`;
- `customInstruction`: `input` (`format: "text"`). The plugin reads `model`, `style`, and `customInstruction` via `localConfig`; the host never injects them into `input`.

**`translate` input.** One chunk per call (max 1000 unique lines, 20 000 chars,
and 20 chunks per song; `logInput: false`):

```json
{
  "lines": ["line 1", "line 2"],
  "to": "vi",
  "song": { "title": "", "artist": "", "lyrics": "full song lines joined by \\n (<= 20000 UTF-16 units)" }
}
```

**`translate` output.** JSON array with the **exact same length and order** as
the input `lines`, each element `{text, detected?}`:

- `text`: required string, cleaned (controls/bidi stripped, newlines/tabs collapsed to space), max length `4 * source.length + 200` UTF-16 units.
- If strictly more than half of the non-blank source lines come back empty, the chunk is rejected.
- `detected`: optional BCP 47 tag (`^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8}){0,3}$`); dropped if it matches `to` on a changed line.
- An echo response (every returned line equals its trimmed source) or rejected output combined with a sticky fetch failure reports that fetch failure.

**Error folding.** `auth` -> bad key, `quota` -> quota, `rateLimited` -> rate
limit (pauses plugin), `network`/timeout -> network, `unavailable`/`unsupported`
-> server.

## Streaming scripts

Type `streaming` declares `search` and `stream`, and may declare
`autocomplete`, `lyrics`, and browse scripts (`home`, `genre`, `album`,
`playlist`, `artist`, `related`, `resolve`, plus custom non-fixed scripts).
All inputs are JSON objects. Text lengths count Unicode code points unless
noted; text is cleaned (control, bidi, and zero-width characters removed,
trimmed). Invalid items are dropped individually with fixed-reason notes.

**Ids** are passed back untouched (never trimmed): 1-200 code points, no
control chars, not `.` or `..`, not URL-shaped (`://` or leading `//`), no
unpaired UTF-16 surrogates.

**`search`.** Input: `{query, next?, filter?}` (`query` 1-2000 code points).
Output: `{sections?, items?, filters?, next?}`:

- Non-empty `sections` (max 20) wins over `items` (which becomes one untitled `list` section); neither is invalid.
- Section: `{title? (cut at 100), layout? ('top'|'list'|'shelf', else 'list'), items, more?}`. Lazy sections (no `items` array), empty sections, and `more.script` are dropped on `search`. `more.filter` (1 B..8 KiB) switches to that filter.
- Max 200 cards across all sections per page; repeated card ids within a section are dropped.
- `filters`: max 20 `{title (1-50), input (1 B..8 KiB)}`. Do not include an "All" chip (the app adds it automatically for the unfiltered query).
- `next`: string `1 B..8 KiB` not equal to the input `next`, else treated as absent.

**Card.** `{kind?, id, title, subtitle?, artist?, artists?, album?, albums?, durationMs?, artworkUrl?, webUrl?, plays?, hasLyrics?}`:

- `kind`: `'track'` (default), `'album'`, `'playlist'`, or `'artist'` (anything else drops the card).
- `title`: required, 1-300 code points. `subtitle` <= 300, `artist` <= 200 (absent if over).
- `artists`: max 10 `{id?, title (1-200)}` (invalid `id` dropped).
- Album: `album` string and/or `albums[0]` `{id?, title}` (1-300).
- `durationMs`: integer `1..86400000` (24 h), else unknown.
- `plays`: integer `0..10000000000000`, else unknown.
- `hasLyrics`: only `true` counts (omit rather than sending `false`).
- `artworkUrl`, `webUrl`: absolute `https` URL, printable ASCII, <= 2000 chars, no userinfo, no written port (`:443` included), else absent. `artworkUrl` host must be declared in `metadata.hosts` (redirects up to 3 hops to public `https` hosts without ports are allowed).
- Track cards should provide `artist`; `subtitle` carries extra info only and must not repeat `artist`, `album`, kind, count, or source name.

**`stream`.** Input: `{id, fresh?}` (`fresh: true` sent only on refresh).
Output: `{url, headers?, mimeType, bitrate?, expiresAtMs?}`:

- `url`: absolute `https`, <= 8 KiB, no written port, no userinfo; host must be in `metadata.hosts`. Redirects (max 3, public `https` without ports) need not be declared and receive only `user-agent`, `accept`, and `accept-language`.
- `headers`: optional object, max 20 string pairs filtered by plugin request header rules; `range` and `if-range` are stripped.
- `mimeType`: <= 200 chars, no controls; prefix before `;` must match `^(audio|video|application)/[a-z0-9!#$&^_.+-]+$` (normalised lower-case; parameters stripped). Checked after `url` and `headers`.
- Playable types: `audio/mpeg`, `audio/mp3` (mp3); `audio/mp4`, `audio/x-m4a`, `video/mp4` (mp4); `audio/webm`, `video/webm`, `audio/x-matroska` (webm); HLS `application/vnd.apple.mpegurl`, `application/x-mpegurl`, `audio/mpegurl`, `audio/x-mpegurl` (VOD CMAF fMP4 AAC only, clear or single-key `AES-128` CBC+PKCS7; DRM/`SAMPLE-AES`, MPEG-TS, live, and byte-range playlists are refused; playlists and every segment/key URL must stay on declared hosts before redirects). Other well-formed types read as unsupported.
- `bitrate` and `expiresAtMs` (UTC epoch ms): positive integers, else unknown.

**`autocomplete`.** Input: `{query}`. Output: JSON array of strings (not an
object). Cleaned, 1-200 code points, deduplicated, first 10 kept. Runs outside
the per-install queue with empty non-persistent `localStorage` and a 5 s wall;
newer calls cancel older ones.

**`lyrics` (optional).** Input: `{id}` (always an object, unlike `lyrics`
plugins). Output: identical to `lyrics` plugins (`null`, `{instrumental: true}`,
or `{data, type?}` <= 1 MiB). Clean BOM/CRLF/credits. `null` and script errors
of kind `unavailable`/`unsupported` cache as "no lyrics" for 14 days; never
return `null` after a failed fetch. Runs on the install queue (20 s wall, 10 s
queue cap, preemptable by active `stream`); `rateLimited` does **not** pause
the streaming plugin (lyrics keeps its own backoff).

### Browse scripts

Optional scripts (`home`, `genre`, `album`, `playlist`, `artist`, `related`,
`resolve`) reuse the card, id, and link rules above. Browse readers cap raw
array walks at 4x the item cap (`200*4` page items, `500*4` detail tracks,
`20*4` tabs, `200*4` genres) and keep the first 20 drop notes.

**Custom script references.** Tabs, lazy sections, and `more` reference a
script by manifest key or unique file name matching `^[A-Za-z0-9_.-]{1,64}$`.
Fixed keys (`search`, `stream`, `autocomplete`, `lyrics`, `home`, `genre`,
`album`, `playlist`, `artist`, `related`, `resolve`) and their files are
refused, as are file names shared by two keys. Call shape: `{script, input?}`
(`input` string <= 8 KiB, default `""`), delivered as `{input}` (plus `next` on
paged calls).

- **`home`.** Input `{}`. Output: either a page object (`{sections?, items?, next?}`) or an array of 1-20 tabs `{title (1-50), script, input?}`.
- **Page scripts** (tabs, `more`, `genre` page). Input `{input, next?}`. Output `{sections?, items?, next?}` (filters ignored). Sections may be **lazy** (no `items`, carry `{script, input?}`) and may set `more: {script, input?}`. Flat pages (`items`, no `sections`) may set `rank: true` (ignored with sections). Lazy section answers (`{input}`, no `next`) drop nested lazy sections and `more`.
- **`genre`.** Two shapes on the same script:
  - List (`{}`): array of 1-200 `{title (1-100), input (1 B..8 KiB), group? (cut at 100)}` in at most 30 groups. `color` and `script` are ignored (tile colour is derived from title; every entry opens `genre`). Entries without `input` are dropped; 0 valid entries is invalid.
  - Page (`{input, next?}`): returns a page for that genre.
- **`album`, `playlist`, `artist`.** Input `{id, next?}`. Output: wrapper `{info, tracks?, sections?, next?}` or flat header fields alongside `tracks`/`items`, `sections`, `next` (`tracks` wins over `items`). Header: `title` (required on page 1, 1-300), `subtitle` (<= 300), `artists` (max 10) or `artist` (<= 200), `artworkUrl`, `webUrl`, `description` (plain text, max 5000 code points, 3+ newlines collapsed to 2), `year` (`1000..9999`), `trackCount` (`0..1000000`). `tracks` keeps track cards only, max 500 per page. Continuation pages (`next` set) ignore header fields.
- **`related`.** Input `{id, next?}` (track id). Output: page.
- **`resolve`.** Input `{url}` (normalised `https`, <= 2000 chars, public host, no port/userinfo). Called only after `metadata.regexp` matches in a bounded isolate (100 ms match cap, 2 s spawn cap). Output: a single valid card object.

**Errors, timing, and queue.** `autocomplete` has a 5 s wall; `search`,
`stream`, and browse scripts have a 20 s wall. Inputs are never written to the
run log. One script runs at a time per install; `stream` for the active track
preempts an in-flight `search`/browse/lyrics call once and re-runs it after
`stream` finishes (scripts must tolerate re-execution). `auth` signals whole-source
credential failure (use `unavailable` for a single gated track). On browse
scripts, unreadable output after a sticky fetch failure reports that failure;
on `search`, unreadable output stays invalid output.

## Chat scripts

Type `ai-chat` declares `script.chat` and a required `chat` manifest block.
`execute(input)` runs as a [streaming run](#streaming-runs) (`emit` available)
with `logInput: false` and no persistent `localStorage` (starts empty, never
saved; key rotation lives within one run).

**Manifest.** `metadata.type: "ai-chat"`, no wildcard hosts, `script.chat`
required, `chat` block required (refused on all other kinds):

```json
"chat": {
  "models": [
    {"id": "gemini-2.5-flash", "title": "Gemini 2.5 Flash", "tools": true, "vision": true, "context": 1048576}
  ],
  "custom": {"tools": true, "vision": false, "context": 32768},
  "keyField": "apiKeys",
  "idleTimeoutSec": 90
}
```

- `models` (optional, 0-50): capability overlay keyed by unique `id` (`^[A-Za-z0-9._:/@-]{1,120}$`), `title` (1-80, defaults to `id`), `tools`/`vision` bools (default `false`), `context` int `1024..10000000` (default `32768`).
- `custom` (optional): fallback capabilities for models without an overlay entry; defaults `{tools: false, vision: false, context: 32768}`.
- `keyField` (optional): key of a `required` `input` or `list` field in `config`.
- `idleTimeoutSec` (optional): int `1..90`, default `90` (max silence between emits).
- `config.model` must be a `single` `select` with `options` and/or `custom: true` (need not be `required`).

**Input.**

```jsonc
{
  "v": 1,
  "model": "gemini-2.5-flash",
  "system": "...",
  "boundary": "k7f3a9c2e1",
  "messages": [
    {"role": "user", "parts": [
      {"type": "text", "text": "..."},
      {"type": "data", "source": "lyrics", "text": "..."}
    ]},
    {"role": "assistant", "parts": [
      {"type": "text", "text": "..."},
      {"type": "tool_call", "id": "t3-r1-0", "providerId": "call_abc", "name": "search_library", "args": {"query": "..."}}
    ], "provider": {}},
    {"role": "tool", "parts": [
      {"type": "tool_result", "id": "t3-r1-0", "providerId": "call_abc", "name": "search_library",
       "content": [{"type": "text", "text": "..."}], "isError": false}
    ]}
  ],
  "tools": [{"name": "search_library", "description": "...", "parameters": {}}],
  "toolChoice": "auto",
  "options": {"maxOutputTokens": null}
}
```

- **Parts:** `text`, `data`, `tool_call`, `tool_result` (`image` is reserved and dropped by plugins). Reject unknown `v` with `ai:bad_request`.
- **`data` parts:** untrusted text (`source` in `lyrics`, `queue`, `now_playing`, `track`, `album`, `artist`, `genre`, `language`, `playlist`, `input`). Render as `<data-{boundary} source="...">...</data-{boundary}>` inside the user turn, never as plain instructions.
- **Tools:** `parameters` uses a JSON Schema subset (`type`, `properties`, `required`, `items`, `enum`, `minimum`, `maximum`, `maxItems`, `description`). Provider-side tools (web search, grounding, URL context, code execution, MCP) are banned: offer only the `tools` array from the input. On the final round, `toolChoice` is `"none"`.
- **Host input guarantees:** total `input` <= 768 KiB UTF-8 and within model `context`; each tool result <= 16 KiB; `provider` blobs <= 256 KiB/message and 4 MiB/conversation, echoed (along with `providerId` matching `^[A-Za-z0-9_.:-]{1,64}$`) only to the same install, version, and model; mismatched historical turns are flattened to text.

**Emits.** `{"t":"text","d":"<delta>"}` and
`{"t":"status","s":"thinking"|"generating"}` (unknown `t` ignored). Coalesce
text deltas to at most one emit per 50 ms or 256 characters and flush before
returning. Emitted text is shown live and retained only if no final result
arrives (capped at 256 KiB).

**Final result.** `Response.success({...})` (<= 2 MiB):

```jsonc
{
  "finish": "stop" | "tool_calls" | "length" | "blocked",
  "text": "<full assistant text, thinking excluded>",
  "toolCalls": [{"providerId": "call_abc", "name": "search_library", "args": {}}],
  "usage": {"input": 1234, "output": 321},
  "provider": {}
}
```

`toolCalls` is capped at 8 per round (24 per turn). Unparseable tool arguments
must be sent as a raw string (`"args": "<raw>"`, never `{}`) so the host returns
an error tool result. Empty text with empty `toolCalls` is rejected unless
`finish` is `"blocked"`.

**Errors.** `Response.error("ai:<code>", {kind, retryAfterSec})` with the code
only (never include provider text in the message; log masked details to
`console` if needed). Unknown codes become `server`; `no_key` is never a plugin
code.

| `code` | `kind` | Meaning |
|---|---|---|
| `key` | `auth` | Invalid API key |
| `quota` | `quota` | Account out of quota |
| `rate_limit` | `rateLimited` | Rate limited (`retryAfterSec` if known); no auto-retry |
| `config` | `invalidResponse` | Incomplete plugin settings (e.g. custom preset missing URL) |
| `bad_request` | `invalidResponse` | Provider rejected the request |
| `model_not_found` | `invalidResponse` | Model missing or implies banned provider-side tools |
| `context_length` | `invalidResponse` | Conversation exceeds model context |
| `too_large` | `invalidResponse` | Request too large; never triggers key rotation |
| `blocked` | `invalidResponse` | Model safety filter refused |
| `empty` | `invalidResponse` | Model returned empty output |
| `server` | `server` | Provider or plugin failure |

## Seekbar plugins

Type `seekbar` is purely declarative: no `script` key, no `src/` code, no
`metadata.hosts` (absent or `[]`), no `config` (absent or empty), required
`metadata.license` (1-64 code points), and required `seekbar` block. Install
validation is strict (unknown keys or out-of-range values fail install); load
parsing of already-installed skins is lenient (clamps ranges, drops bad
optional parts, falls back to flat track). See [seek-bar.md](seek-bar.md#plugin-skins-and-lottie-thumb)
for rendering behaviour.

### Package and asset caps

- Zip <= 1 MiB, unpacked <= 1 MiB, max 50 zip entries.
- Assets live flat under `assets/<name>.(png|webp|json)` where `<name>` matches `[A-Za-z0-9_.-]{1,64}`.
- Images (`png` or `webp`, extension must match header, no APNG `acTL` or animated WebP `VP8X` anim flag): <= 512 KiB, each side `1..2048` px. Sprite strip width must be divisible by `frames`.
- Lottie (`json`): <= 256 KiB; validated against a strict render-time whitelist (`lottie_rules.dart` / `hilody-plugins/tools/check_seekbar.py`): max depth 32, max 20 000 JSON nodes, `fr` `1..60`, `op - ip` `1..300` frames, `w`/`h` `1..1024`, `ddd` 0/absent, empty/absent `assets`/`fonts`/`chars`, 1-20 layers of type `3` (null) or `4` (shape) only, unique int `ind`, acyclic `parent`, no mattes (`tt`/`td`), no effects (`ef`), no expressions (`x` string), no `slots`/`sid`, no dashed strokes (`d` on `st`/`gs`), only shape types `gr`, `sh`, `rc`, `el`, `sr` (max 64 star points), `fl`, `st`, `gf`/`gs` (1-16 stops), `tr`, `tm`, strict key whitelist, finite numbers `|n| <= 1e5`, easing handles `x` in `0..1`, `y` in `-1..2` (max 64 distinct curves), max 8 `recolor` group names (1-64 chars, each must exist as a `gr` `nm`), and `paused` frame `< op - ip`.

### `seekbar` block schema

Top-level keys (strictly whitelisted): `track` (required), `colors`, `baseline`
(`0.2..0.9`, default `0.5`, fraction of 72 dp band), `glow` (`0..16`, default
`0`), `thumb`, `emitter`.

Colours (`SkinColor`) accept a theme role (`primary`, `secondary`, `tertiary`,
`onSurface`, `onSurfaceVariant`) or `#rrggbb` (6 hex digits, no alpha).

- `colors`: `{primary?, secondary?}` (each `SkinColor`; omitted follows theme).
- `track` (`kind` required; keys outside that kind are refused):
  - `bars` | `dots` | `line` | `mirror`: `density` (`loose`|`mid`|`dense`, default `mid`), `color` (`solid`|`grad`|`height`, default `solid`), `rest` (`dim`|`outline`|`hide`, default `dim`).
  - `squig`: `amplitude` (`low`|`mid`|`high`, default `mid`), `wavelength` (`short`|`mid`|`long`, default `mid`), `motion` (`drift`|`music`|`still`, default `drift`), `thumb` (`bar`|`dot`|`none`, default `bar`).
  - `strands`: `count` (int `2..4`, default `4`), `amplitude` (`low`|`mid`|`high`, default `mid`), `motion` (`drift`|`music`|`still`, default `music`), `thumb` (`bar`|`dot`|`none`, default `bar`), `pinch` (bool, default `false`), `color` (`solid`|`grad`|`perStrand`, default `solid`).
  - `flat`: `thickness` (`thin`|`mid`|`thick`, default `mid`), `thumb` (`bar`|`dot`|`none`, default `bar`), `color` (`solid`|`grad`, default `solid`), `stroke` (`solid`|`dots`|`dashes`, default `solid`).
- `thumb` (optional; exactly one of `image` or `lottie` required):
  - Common: `size: [w, h]` required (`w` `4..64`, `h` `4..72` dp), `anchor: [x, y]` (`0..1`, default `[0.5, 0.5]`).
  - Sprite (`image`: `assets/<name>.png|webp`): `frames` (`1..64`, default `1`), `fps` (`1..30`, default `12`), `tint?` (`SkinColor`), `paused` (`0..frames-1`, default `0`).
  - Lottie (`lottie`: `assets/<name>.json`): `recolor?` (`Record<groupName, SkinColor>`, max 8), `paused` (int `>= 0` frame index or `"freeze"`, default `0`).
- `emitter` (optional; particles spawned while playing): `image` (`assets/<name>.png|webp`, required), `size` (`[w, h]`, required), `rate` (`> 0..20` /s, required), `life` (`[min, max]` with `0 < min <= max <= 3.0` s, required), `velocity` (`{x: [min, max], y: [min, max]}` within `-200..200` px/s, required), `tint?` (`SkinColor`), `spin` (`[min, max]` within `-720..720` deg/s, default `[0, 0]`), `fade` (bool, default `false`).

## Settings inputs

Single-line `input` fields with `format: text` (and `list` of `text`) request
plain Latin keyboard input without IME autocorrect or suggestions (so Telex
composition does not interfere with keys, ids, or URLs). Use `format: multiline`
for prose. The one exception is `customInstruction` on `ai-translate` plugins:
the manifest requires `format: text` and the settings form enables normal prose
typing for it.

## What is absent

Absent from the runtime: `XMLHttpRequest`, `WebSocket`, `require`, `import`,
`setTimeout`, `setInterval`, modules, filesystem/process APIs, WebView, and
`cacheStorage`.

`eval` and `Function` are deleted from `globalThis`, so `eval(...)` and
`Function(...)` throw `ReferenceError`. Reading `.constructor` on any function
(plain, async, generator, async generator, bound functions, classes) throws
`TypeError: Hilody plugins cannot compile code at run time (eval / Function are disabled)`.
Only package files execute; `load(name)` is unaffected.

Author compatibility note: `instanceof Function`, `Function.prototype` by name,
reading `.constructor` on a function, Babel class helpers, and `Function('return this')` do not
work. Use `Object.getPrototypeOf(function () {})` for the function prototype
and `globalThis` for the global object.
