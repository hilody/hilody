# Online contract fixtures

Real outputs of the streaming plugins' scripts, read by `test/online/contract/fixtures_test.dart` (search, stream, autocomplete: Audius, Jamendo, YouTube, Bilibili, SoundCloud, ZingMP3) and `test/online/contract/browse_fixtures_test.dart` (home, genre list and page, album, playlist, artist, related, resolve: Audius, Jamendo, Bilibili, SoundCloud, ZingMP3) to prove the online contract readers accept what real plugins answer. None of these plugins needs a key. The tests never touch the network or the plugins clone.

## Record

Network needed; run by hand, never in CI. `<plugins-clone>` is your checkout of the plugins repository; `--ip` is **required** and repeatable: pass your own public address(es) (`<public-ipv4>`, and `<public-ipv6>` when you have one) so the guard refuses any file that holds them. Never write them into a file. From the repo root:

```bash
node test/online/fixtures/record-fixtures.js \
  <plugins-clone> test/online/fixtures --ip <public-ipv4> [--ip <public-ipv6>] [--only <slug>] [--f0]
node test/online/fixtures/record-fixtures.js \
  --check test/online/fixtures --ip <public-ipv4> [--ip <public-ipv6>] [--plugins <plugins-clone>]
node test/online/fixtures/fixture-guard-selftest.js
```

- One recorder for every fixture. Without `--f0` it records the browse chain of Audius and Jamendo and everything of Bilibili, SoundCloud and ZingMP3 (fallback: `archive-source` when ZingMP3's `search` fails live; not needed in the last recording). `--f0` also re-records the first fixtures (audius, jamendo, youtube search / stream / autocomplete).
- `--check <dir>` runs the leak guard over every committed `*.json` and never touches the network (`--plugins` adds the plugins' config defaults, e.g. ZingMP3's public web keys). `fixture-guard-selftest.js` proves the guard refuses planted tokens, wrapped cache values, signed query strings, IP addresses and IP-literal hosts.
- Every script runs through the plugins clone's `tools/harness/source_harness.js` (note: `record-fixtures.js` currently still points at the old `tools/source_harness.js` path) with the app runtime's limits (10 sends, 20 s) and **`cacheStorage` off** (`disableCacheStorage`), as in the app.
- Each step runs **cold** (empty plugin storage) and then **warm** (the storage the previous step left; for the first step, the storage of its own cold run). The warm output is the fixture. A line is printed per step: `slug script cold:<status>/<sends> warm:<status>/<sends> <ms>`.
- Browse chain: `home` -> `genre {}` (`genre-list.json`) -> `genre {input}` (`genre-page.json`, only when the list is a canonical array with a string `input`; otherwise `skipped:no-genre-input`) -> `album`, `playlist`, `artist` -> `related` (the first of up to 5 sampled tracks whose list is not empty; when every candidate fails it prints `skipped:error:<status> <message>` and the run exits non-zero) -> `resolve` (the sampled track's https link the manifest `regexp` accepts, else the first track card's). Ids come from cards of that kind in home / search, else from a track card (archive: the part before `:`; Bilibili: the BV id; SoundCloud, Audius, ZingMP3 albums: a playlist card id). A step with no id prints `skipped:no-id`.
- SoundCloud also runs `stream` for the first 10 search track cards and prints how many answer a progressive file (mime type only, never a URL); only the first answer is kept as `stream.json`.
- Counts assume **near-empty plugin storage**: without `cacheStorage` the plugins cache pages into the 64 KiB storage; once it is full, token saves fail silently, so real calls can cost the session / scrape sends again. The warm counts are therefore the best case of a used install, not a guarantee.
- Harness limits: it enforces no `https`, no `metadata.hosts` and no refused redirects; the readers and the app runtime do. SoundCloud's 401 path (token refresh) is not reproducible live: its 7 / 14-send worst case is a static count of the plugin code.

## Sanitising and the guard

The repo is public: no cookie, client id, key, signature, token, IP address or opaque `next` token may be committed.

- `stream.json`: the `url` keeps scheme and path (a `googlevideo.com` host becomes `rr1---sn-fixture.googlevideo.com`, because its label names the recorder's nearby cache node); the query becomes `fixture=1` and the fragment is dropped (signed links carry the recorder's IP and a signature).
- Browse outputs: a `url` / `artworkUrl` / `webUrl` keeps its query unless it holds a key-shaped parameter (then `fixture=1`); every `next` (numbers too) becomes `next-fixture-<n>`; links and e-mail addresses leave `description` / `subtitle`; tracking parameters (`search_id`, `spm_id_from`, `vd_source`, `share_source`, `share_medium`, `mibextid`, `utm_*`, ...) are dropped.
- `fixture-guard.js` then refuses (the recorder writes nothing, exits non-zero): any storage value of the run (decoded, `{e, v}` cache wrapper unwrapped, raw / URL-encoded / base64), any config default that looks like a key, any `--ip` (dotted, dashed, `/ip/<addr>/`, decimal, IPv6 full and compressed), any IP-literal host or query value, any key-shaped parameter (`ip`, `oi`, `sig`, `lsig`, `token`, `key`, `client_id`, `w_rid`, `authen`, `hmac`, `acl`, `exp`, ...), credential headers, any e-mail address in any string, and any non-null `next` that is not `next-fixture-<n>` (numbers and objects included). Key-parameter and IP-literal rules run on URL strings (also inside arrays, `//` links and percent-encoded) and header values only, never on titles ("Sign of the Times" passes); the `--ip` addresses and token-shaped storage secrets are searched in every string, and short tokens (8+ characters) of small storage values in URL strings.
- A human reads the fixture diff before commit; known guard gaps: a signed URL in the middle of free text, a double-encoded query, an IP in base64, a short (8-15 character) storage token outside a URL, a cursor under another key name.
- Never commit unsanitised output. Re-record when a plugin's output contract changes.

## Provenance

Recorded live on 2026-12-01 (the first recording, 2026-11-28, is marked in the table), query `Blinding Lights` (autocomplete `blinding`), stream of the first of up to 5 sampled search tracks that answers (a preview-only track is skipped; a failure of all prints `skipped:error:<status> <message>` and fails the run). The candidate may be another uploader's track on SoundCloud; its `stream.json` only holds a CDN path. Cold / warm = sends of that run; ms = warm run. The rows of the first recording were recorded with `cacheStorage` on and are one (cold) run: they are not comparable with the cold / warm columns, which match the app (this corrects the earlier line that these counts "carried storage").

| Slug | Script | Plugin version | Cold sends | Warm sends | ms | Source |
|---|---|---|---|---|---|---|
| audius | search | 4 | 1 | - | 1579 | live (2026-11-28) |
| audius | stream | 4 | 1 | - | 1065 | live (2026-11-28) |
| audius | autocomplete | 4 | 2 | - | 1796 | live (2026-11-28) |
| jamendo | search | 1 | 1 | - | 771 | live (2026-11-28) |
| jamendo | stream | 1 | 1 | - | 651 | live (2026-11-28) |
| jamendo | autocomplete | 1 | 1 | - | 536 | live (2026-11-28) |
| youtube | search | 3 | 1 | - | 788 | live (2026-11-28) |
| youtube | stream | 3 | 2 | - | 1076 | live (2026-11-28) |
| youtube | autocomplete | 3 | 1 | - | 210 | live (2026-11-28) |
| audius | home | 4 | 2 | 0 | 1 | live |
| audius | genre-list | 4 | 0 | 0 | 1 | live |
| audius | genre-page | 4 | 1 | 1 | 243 | live |
| audius | album | 4 | 2 | 2 | 1874 | live |
| audius | playlist | 4 | 2 | 2 | 909 | live |
| audius | artist | 4 | 2 | 2 | 1525 | live |
| audius | related | 4 | 2 | 2 | 459 | live |
| audius | resolve | 4 | 2 | 2 | 458 | live |
| jamendo | home | 1 | 3 | 0 | 2 | live |
| jamendo | genre-list | 1 | 0 | 0 | 2 | live |
| jamendo | genre-page | 1 | - | - | - | skipped: no-genre-input |
| jamendo | album | 1 | 1 | 1 | 490 | live |
| jamendo | playlist | 1 | - | - | - | skipped: no-id |
| jamendo | artist | 1 | 1 | 1 | 519 | live |
| jamendo | related | 1 | 1 | 1 | 512 | failed live; hand-written |
| jamendo | resolve | 1 | 1 | 1 | 501 | failed live; hand-written |
| bilibili | search | 3 | 2 | 0 | 1 | live |
| bilibili | stream | 3 | 2 | 2 | 575 | live |
| bilibili | autocomplete | 3 | 2 | 1 | 363 | live |
| bilibili | home | 3 | 3 | 2 | 764 | live |
| bilibili | genre-list | 3 | 0 | 0 | 1 | live |
| bilibili | genre-page | 3 | 2 | 1 | 581 | live |
| bilibili | album | 3 | 2 | 1 | 381 | live |
| bilibili | playlist | 3 | 2 | 1 | 330 | live |
| bilibili | artist | 3 | 2 | 1 | 419 | live |
| bilibili | related | 3 | 2 | 1 | 519 | live |
| bilibili | resolve | 3 | 2 | 1 | 244 | live |
| soundcloud | search | 7 | 1 | 0 | 1 | live |
| soundcloud | stream | 7 | 2 | 2 | 794 | live |
| soundcloud | autocomplete | 7 | 1 | 1 | 103 | live |
| soundcloud | home | 7 | 2 | 2 | 1534 | live |
| soundcloud | genre-list | 7 | 0 | 0 | 0 | live |
| soundcloud | genre-page | 7 | 1 | 1 | 1735 | live |
| soundcloud | album | 7 | 1 | 1 | 548 | live |
| soundcloud | playlist | 7 | 1 | 1 | 514 | live |
| soundcloud | artist | 7 | 2 | 2 | 755 | live |
| soundcloud | related | 7 | 1 | 1 | 453 | live |
| soundcloud | resolve | 7 | 1 | 1 | 408 | live |
| zingmp3-source | search | 3 | 2 | 0 | 1 | live |
| zingmp3-source | stream | 3 | 2 | 1 | 139 | live |
| zingmp3-source | autocomplete | 3 | 1 | 1 | 136 | live |
| zingmp3-source | home | 3 | 2 | 1 | 207 | live |
| zingmp3-source | genre-list | 3 | 0 | 0 | 1 | live |
| zingmp3-source | genre-page | 3 | 2 | 1 | 360 | live |
| zingmp3-source | album | 3 | 2 | 1 | 314 | live |
| zingmp3-source | playlist | 3 | 2 | 1 | 255 | live |
| zingmp3-source | artist | 3 | 2 | 1 | 250 | live |
| zingmp3-source | related | 3 | 3 | 2 | 384 | live |
| zingmp3-source | resolve | 3 | 2 | 1 | 163 | live |

SoundCloud progressive check (re-recorded 2026-12-01; first 10 search track cards, `stream` once each): **0 / 10 progressive**. Eight answered `application/vnd.apple.mpegurl` (HLS); two failed with a script error: "Track yêu cầu gói SoundCloud Go+ (chỉ có bản nghe thử 30s)" (preview-only track) and "Không tìm thấy transcoding âm thanh (HLS / Progressive) khả dụng" (no usable transcoding). So `soundcloud/stream.json` is HLS and the app reads it as `StreamPlayable` (`StreamContainer.hls`).

How to read the table: a first-step warm row with 0 sends and 1-2 ms (search, home, genre-list) is a hit on the plugin's own page cache from the cold run, not token reuse. The hand-written Jamendo rows show the counts of the failed live run.

SoundCloud sampling: its search returns uploads of private people, so the recorder samples the chain (stream, artist, related, resolve) from a public artist: an `artist` card, else a track whose artist is the sample query's artist (`The Weeknd`), else the next track for `stream` / `related` only (`PUBLIC_ARTIST_FIRST` in `fixture-chain.js`). `artist` and `resolve` take only that artist's cards: with none the step prints `skipped:no-public-artist` and the run exits non-zero. The artist page and the resolve fixture are The Weeknd's; the other search and home cards are the listings the plugin returns. The sanitiser also removes every `http(s)://` link and e-mail address from `description` / `subtitle`.

No fixture was recorded through the `archive-source` fallback (ZingMP3 answered). Skipped: `jamendo/genre-page` (no genre page: its genre list has no `input`), `jamendo/playlist` (no playlist card in home or search, so no id). Hand-written: `jamendo/related` and `jamendo/resolve` (see below). In all 56 files: the 9 first fixtures and 47 new ones (45 live, 2 hand-written).

## Known deviations the fixtures keep

- `audius/search.json` (first recording) had its `next` rewritten to `next-fixture-1` in place, to follow the `next` rule; it was not re-recorded.
- `bilibili/genre-page.json` was re-sanitised offline (tracking parameters such as `search_id` dropped from `webUrl`); Bilibili was not re-recorded.
- `jamendo/autocomplete.json` is `{ "suggestions": [] }`; the contract is a plain array, so the reader refuses it.
- `jamendo/search.json` filters carry `id` instead of `input`; the reader drops all six with a note.
- `jamendo/home.json` is `{ "sections": [] }`: every Jamendo listing call (`tracks/` with `order` / `fuzzytags`) returned no result when recorded, so the reader refuses the empty page.
- `jamendo/genre-list.json` is an object `{ "items": [{id, title, artworkUrl}] }` (tiles), not the canonical array with `input`: the reader refuses it, and there is **no `jamendo/genre-page.json`** (its `genre.js` reads `input.id`). Same shape for `archive-source`.
- `jamendo/related.json` and `jamendo/resolve.json` are **hand-written** from the plugin code and `jamendo/search.json`: `tracks/?id=<id>` returned no result for every track id tried, so the live scripts answered "not found". The hand-written outputs have the shape the plugin builds (`resolve` = one track card; `related` = `{title, items}` of other track cards).
- `jamendo/album.json` and `artist.json` answer the flat form `{title, ..., items}`.
- `soundcloud/stream.json` is an HLS playlist (`application/vnd.apple.mpegurl`): `StreamPlayable` (`StreamContainer.hls`).
- Bilibili: some card `webUrl` / `artworkUrl` links are `http://` (the reader drops them) and covers are on `*.hdslb.com`, which the manifest hosts do not list, so no Bilibili cover persists; `resolve` fails for the `av` links of its own search cards (the recorder resolves an https `BV` link).
- Audius, Bilibili, SoundCloud and ZingMP3 genre lists are canonical arrays and each has a genre page.
