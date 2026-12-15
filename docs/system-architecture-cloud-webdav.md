# WebDAV sources

Create one provider per account with `createWebDavProvider` and a caller-owned
`SourceHttpClient` configured with the shared host limiter. Supply a password
for login or a stored auth map for reopening. Persist only the returned auth
map as the credential. Basic credentials travel in the Authorization header.
The account HTTP client accepts user-selected servers with untrusted TLS
certificates. Use a trusted network and prefer HTTPS and app passwords.

## Listing

The root Depth 0 request asks for resource type, last modification, size,
etag, ownCloud file ID and Nextcloud child counts. Subsequent requests omit
unsupported extensions. PROPFIND allows gzip. A Depth infinity trial and a
one-byte identity GET measure listing and byte-range support. The connection
keeps the result in memory and scan checkpoints carry it across sessions.
A cold single-resource probe reads just Depth 0. Use a scan cursor for
negotiated listing and range flags. An HTTP 404 on that resource can confirm
absence. Other errors cannot.

| Observed server | Change signal | Move key | Full listing |
| --- | --- | --- | --- |
| Nextcloud with root etag and file ID | Tree etag | File ID | Breadth first, Depth 1 |
| rclone | None | Size and file etag | Infinity when accepted |
| Apache | None | Size and file etag | Depth 1 by default |
| nginx dav-ext without etags | None | None | Depth 1 by default |

A directory etag alone cannot establish that descendants are unchanged.
Nextcloud can miss external writes until the server receives a request at
the changed directory. Full scans therefore visit each directory. Direct
writes to home storage may require the administrator to run
`occ files:scan`. rclone may cache a directory for about five minutes
(`--dir-cache-time`). Recently added songs can appear on a later refresh.

Locators are decoded account-relative paths. Preserve Unicode sequences
and encode each path segment once on requests. Explicit leading parent
segments support account root changes. Ignore foreign hrefs and emit only
a fixed diagnostic code. The shared Depth 1 reader supplies direct children
to browsing and scanning. Folder counts are optional. Browsing sorts by name
and has one page.

The XML reader accepts at most 32 MiB after decompression and rejects
DOCTYPE and truncated documents. The listing guards against repeated paths,
depth over 32 and directories reaching 20,000 children. Infinity yields
partial upserts in groups of 256. Only a clean end authorizes reconciliation
of a requested library root. Directory walks issue up to four requests at
once with the shared limiter enforcing the metered limit. A 30-second idle
period on a body cancels its request and releases the slot.

The shared scan interface represents only whole roots. During a changed
tree walk, an engine implementing `DavBranchState.retainPresentTree` can
skip an equal-etag branch after excluding non-present rows and marking the
others seen. Its `listedChildren` method must return the saved direct
directories for a resumed generation. Otherwise the adapter walks those
branches again. The engine owns revision comparison, move matching,
missing transitions and persistent checkpoints.

## Reading tags

The engine should skip enrichment if the capability probe found no range
support. Playback can consume a 200 response sequentially. The tag reader
requires a 206 with matching Content-Range and exact byte count, and closes
an ignored request immediately. Each GET for a range uses identity encoding.
An inclusive absolute interval addresses the suffix using the listed size.

| Format | Read after the first 32 KiB if needed |
| --- | --- |
| MP3 | Skip APIC bodies, resume at text frames and include the first audio frame. Without ID3v2 read the last 128 bytes and follow an APEv2 footer. |
| FLAC | Skip picture and padding blocks, include stream info and Vorbis comments. |
| MP4, M4A, ALAC | Follow 32-bit or extended box sizes to moov. An oversized moov exhausts the budget. |
| Ogg Vorbis and Opus | Follow lacing through packet two and include up to 64 KiB at EOF. |
| WAV, AIFF, APE, WV, DSF and other formats | Include up to 64 KiB at EOF. Tags between the two reads can be absent. |

Stop after three requests or 256 KiB per track. A budget failure should
keep the filename, record a scan error and advance the tag version.
Transient source errors propagate to the engine. Never retry by downloading
the complete file.

`RangeTagReader` creates temporary sparse files under
`cloud-scan/<hashed account>/<batch>/<hashed locator>/<basename>`.
It decodes up to 16 paths together, maps results back to locators and
deletes the batch even after errors or cancellation. Provide a decoder
that calls `RustTagReader.read` and returns results keyed by absolute path.

Attach `WebDavSidecars.add` to the provider's sidecar callback before
listing. Match lyrics by stem after listing and persist their locators.
`fetchLyrics` accepts UTF-8 with an optional BOM up to 1 MiB. Keep a single
`FolderCoverPass` across enrichment batches. It tries a matching image or
cover, folder and front images, then fills an embedded picture gap if
needed. Artwork has a separate 32 MiB cap. Supply an extraction callback
that runs `RustCoverMaker.extract` with sidecars enabled. Apply returned
folder keys to tracks lacking their own artwork.

## Measurements and outstanding validation

A local Flutter test with a loopback HTTP server streamed 10,000 synthetic
MP3 entries in about 2 seconds on the development host. Reaching 20,000
entries or cutting the XML short produced no complete scope. The synthetic
10,000-track FLAC planner test took 63 ms with a shared in-memory header,
one request per track, 32,768 bytes per track, no extra requests and no
budget failures. The corresponding transfer would be 327,680,000 bytes
before HTTP overhead and artwork. These timings exclude database work,
native decoding and device storage. A separate 17-track test exercised
two mirror batches and one cover fetch with a test decoder.

At 100,000 tracks the first 32 KiB alone would transfer 3.28 GB. A 64 KiB
suffix on every track would raise that estimate to 9.83 GB. Validate with
a real audio corpus before changing the budget. Compare native tags on
originals and mirrors and collect the mean transfer, proportion requiring
extra ranges and fraction exceeding budget. On a Xiaomi phone with rclone
over Wi-Fi, measure total bytes, wall time and battery drain. During a
batch of 16 large FLAC files measure physical blocks in the mirror with
`du` and compare with range bytes and logical file sizes. If storage
allocates the holes, limit logical bytes per batch. These device and
real-library measurements remain pending.
