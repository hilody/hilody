# Subsonic accounts

An account implements `StorageProvider` only. Construction is passive. There is no scheduled job, scanner, folder tree or cursor. Folder requests return a protocol error. Library browse code can call `SubsonicClient.api` for JSON endpoints and map song objects with `SubsonicSong.fromJson`.

## Account lifetime

The account repository owns the HTTP client. Pass exactly one credential to `createSubsonicProvider`. Supply `password` when the user types a new password, or `storedAuth` from `config_json.auth` when reopening an account or leaving the password field blank during an edit. On success, store `ConnectionResult.auth` unchanged. The adapter returns `{mode: "token", t, s}` or, after LDAP fallback, `{mode: "password", p}` with the reversible `enc:` value. Invalid stored credentials fail with `authFailed` before a request is sent. Keep a stable client instance for each authenticated session. Treat the entire auth object as a password. Never print it or log request URLs.

The login ping uses a random 16-byte salt encoded as hex and MD5 of the UTF-8 password followed by the salt. Only code 41 retries with a reversible hex-encoded password. Codes 40 and 50 and HTTP 401 and 403 require login. A non-Subsonic response to ping fails protocol detection. The optional extension discovery enables form POST for JSON calls and structured lyrics. Requests identify Hilody with protocol version 1.16.1. Binary calls use GET.

## Song lifetime

Use `buildSubsonicRow` on the library side of the module boundary to derive tags and names. The opaque locator is the server song ID. The relative path is empty. Navidrome can synthesize paths from tags and gonic can change IDs on a move. Never associate a replacement by matching tags. The revision hashes an ordered JSON projection with sorted nested object keys. Compact browse records lacking full metadata have a null revision. An authoritative song detail can omit optional tags.

Playback and details call `SubsonicSongRefresh.refresh` and own session throttling. Inject `clientFor(uid)` returning null for accounts needing login, and `reportAuthFailed(uid)`. Concurrent calls for a track share the first request and cancellation. The background limiter queue uses a ten-second request deadline after admission. An unchanged revision without an error skips writes. A changed snapshot updates names and tags with the remote reference policy. Error 70 sets `cloud_gone` and a subsequent success clears it. Membership, ratings, status and original addition time survive. Remote library members remain protected by track GC.

Save the image ID in `track_details.cover_src`. After a browse transaction, call `SubsonicCoverImport.load` with the source ID and reference. Downloads in progress are shared per source and image. The native import reads a temporary file and stores artwork under the supplied output directory. The update matches current references on the same live source. The download limit matches the 32 MiB native cap.

## Verification

| Behaviour | Evidence |
| --- | --- |
| Song fields, paths, extension names | Reduced Navidrome 0.64.2 and gonic 0.22.0 spike fixtures. The getSong envelopes reuse recorded album songs. |
| Authentication and form POST | Loopback HTTP tests check token reuse, LDAP fallback, protocol detection, redaction and form encoding. |
| Audio | Loopback tests verify raw format, disabled length estimation, inclusive Range, identity encoding and preservation of HTTP 206 or 200. Consumers distinguish partial and sequential reads by status. |
| Cover errors | The spike observed gonic returning XML with HTTP 200. Loopback tests reject XML, JSON and non-image MIME types. Database tests substitute the native importer. |
| Lyrics | Loopback tests check synced main selection, LRC timestamps and offset, plus legacy lookup by artist and title. |
| Song refresh | In-memory Drift tests count updates and exercise recovery, GC, source isolation and network failures. |
| Public demo | The opt-in test requires LIVE=1. It was not run during implementation. No live compatibility result is claimed. |
