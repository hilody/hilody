# AI chat engine

Read when modifying the AI chat domain model, settings, tools, prompt assembly,
fencing, turn state machine, conversation store, or crash recovery. Covers
`lib/src/ai/{domain,data,state}/` and `lib/src/ai/ai_extension.dart`. Chat UI
and AI Settings live in [ai-ui.md](ai-ui.md); DB tables in
[database.md](database.md); streaming plugin host contract in
[plugin-host-api.md](plugin-host-api.md) and [plugins.md](plugins.md).

## Boundaries, extension hooks, and data model

- **Module boundaries:** `lib/src/ai/domain/` is pure Dart; `lib/src/ai/data/`
  implements DB, plugin-runner, and library/playback adapters; `lib/src/ai/state/`
  holds Riverpod providers and session control. Chat UI lives in
  `lib/src/ai/ui/` (only AI Settings lives in `lib/src/screens/settings/`).
  Nothing in `ai/` imports `screens/`.
- **`AiExtension` (`lib/src/ai/ai_extension.dart`):** Registers `flushChat` on
  both `addFlushHook` and `addLiveFlushHook` (so Android `inactive` / background
  and exit flushes persist streamed `live_text` without building
  `chatSessionProvider` when the user never opened chat), plus the mobile
  `/chat` `GoRoute` (`KPullPage` wrapping `ChatPageMobile`).
- **Play context label:** `aiPlayContextLabelProvider` is populated by
  `AiPlayContextLabelSync` mounted in `AppShell` (`lib/src/shell/ui/app_shell.dart`),
  not by the chat screen, so tool calls work before chat UI opens and follow
  locale changes.
- **Parts JSON versioning (`lib/src/ai/domain/conversation/parts_codec.dart`):**
  Stored `parts_json` wraps `{"v": 1, "parts": [...]}` (`partsJsonVersion = 1`).
  Unknown versions throw `UnsupportedPartsVersion`; bad envelopes throw
  `MalformedParts`. Individual unknown or damaged parts decode as `UnknownPart`
  preserving their raw JSON for forward compatibility.
- **`SkillPart`:** the copy of the skill a user message was sent with (at most
  one, before the chip and text parts). `skillToolScope` is the only reader of
  its tool list and fails closed: a missing or damaged list, an unreadable
  skill part or two of them allow no tool; only a stored `null` allows every
  enabled tool. Damaged content reads as empty. A skill deleted or edited
  later stays in the stored copy until the conversation is deleted, and a
  retry of that turn sends it.
- **No FK to `tracks`:** `ai_messages` never foreign-keys `tracks`; message
  parts store `TrackRefSnapshot` (`{trackId, title, artist, album?}`) snapshots.
  `ai_conversations` binds `(install_id, install_generation = plugins.installed_at, model)`
  without a plugin FK so a reinstall is detected as a distinct generation.

## Settings (`lib/src/ai/data/ai_settings_store.dart`, `lib/src/ai/state/ai_settings_providers.dart`)

Every `decode` throws `FormatException` on unknown values (falling back to
default); every `encode` throws `ArgumentError` on limit violations.

| Key | Default | Role / limit |
|---|---|---|
| `ai.default_permission` | `ask` | `readOnly`, `ask`, `auto` (`AiPermission`) for new chats |
| `ai.instructions` | `''` | Standing user instructions, <= `instructionsMaxChars` (`2000` code points) |
| `ai.tools.<group>` | `true` | 13 per-group privacy switches (`AiToolGroup`, including `online_sources` and `web_search`). The tools page and its count show only the groups the engine has a tool in (`aiShownToolGroupsProvider`) |
| `ai.var_bypass` | `false` | Allows prompt variables to read from a disabled tool group |
| `ai.auto_ask` | `true` | Shows confirmation dialog before enabling `auto` permission |
| `ai.last_plugin` | `null` | Last-used `ai-chat` plugin `installId` |
| `ai.web_plugin` | `null` | Picked `web` plugin `installId`; left out of backups |
| `ai.prompts` | builtin list | Prompt templates in display order; unreadable items kept as `PromptTemplate.unknown` |

## Tools, privacy groups, and adapter workarounds

`aiToolRegistryProvider` (`lib/src/ai/state/chat_providers.dart`) registers
**18 built-in tools** from the chat engine's `toolProviders` (`chatCoreProvider`;
`readToolProvider`, `sourceToolProvider`, `writeToolProvider`)
across 12 `AiToolGroup` privacy groups (`lib/src/ai/domain/settings/tool_groups.dart`,
all exposed in AI Settings).
A disabled group hides its tools from the model and causes `mayExecute` to
refuse them. The skill of the latest user message narrows the offered tools
(`offeredTools(allowed:)`, from `skillToolScope`): a call to a tool it does not
list is a parser refusal, stored `skipped`; `mayExecute` knows nothing of
skills.
A tool that is `onlyWhenAsked` is offered only for a message that asks for it
(`AskedToolsPart`, written by `HilodyChatCore.prepare` from
`PrepareRequest.askedTools`, so a retry asks again). Asked for, it passes the
skill's list but not the group switch, and `mayExecute` refuses it otherwise
(`notAsked`).
While it does, an older turn that called a tool the request does not offer is
sent as text (`buildChatInput`): a provider may refuse such calls, and a model
may repeat them. A turn sent as text that has no text of its own says in one
line which calls were done. `AiTool.run` validates arguments against the schema (returning an
error outcome on schema failures without crash reporting) and lets unexpected
exceptions from `call` propagate to `ToolBatch` so `ctx.report(e, s)` receives
the error and stack trace while storing `'tool failed'`.

| Risk | Tools (18 total) | `AiToolGroup` (`ai.tools.<key>`) |
|---|---|---|
| Read (9) | `get_now_playing` | `now_playing` |
| Read | `get_queue` | `queue` |
| Read | `search_library`, `get_library_overview` | `library_search` |
| Read | `get_lyrics` (reads `storedTrackLyricsProvider`, zero network) | `lyrics` |
| Read | `get_track_info` | `track_info` |
| Read | `get_listening_stats` | `listening_stats` |
| Read | `list_playlists`, `get_playlist_tracks` | `playlists` |
| Read (3) | `list_sources`, `search_source`, `browse_source` | `online_sources` |
| Write (6) | `play_tracks` | `play_control` |
| Write | `queue_tracks`, `remove_from_queue` | `queue_edit` |
| Write | `create_playlist` (`playlistNameMax = 100`) | `playlist_create` |
| Write | `add_to_playlist`, `remove_from_playlist` | `playlist_edit` |

- **Adapter workarounds (`lib/src/ai/data/tool_env_*.dart`):**
  - `playableOf` vs `savableOf` vs `visibleOf`: `get_now_playing`, `get_queue`,
    `play_tracks`, `queue_tracks`, the now-playing / queue variables
    (`{{now_playing}}`, `{{title}}`, `{{artist}}`, `{{album}}`, `{{queue}}`),
    and the now-playing chip resolve tracks via `playableOf` (`forPlay: true`)
    so online/non-Library playing or queued songs stay addressable.
    `create_playlist` and `add_to_playlist` (including `playlistId: 0`
    Favorites) resolve via `savableOf` (`forSave: true`, SQL
    `savableTrackWhere`: `lib = 1 OR (status = 'remote' AND dup_hidden = 0)`),
    accepting Library songs and non-duplicate-hidden online songs while
    refusing excluded local files, missing, hidden, and duplicate-hidden rows.
    Saving an online song to a user playlist or Favorites puts it in the
    Library (`in_library = 1`, `lib = 1` via the `playlist_entries_library_*`
    triggers, matching the Online tab's "Add to playlist"); `ToolPreview.newToLibrary`
    counts picked online songs not yet in the Library for the confirm card.
    `remove_from_playlist`, lyrics (`get_lyrics` and `{{lyrics}}`), and library
    reads stay on `visibleOf` (explicit lyrics policy). `get_queue` and
    `{{queue}}` share `queueEntryRow` (`tool_rows.dart`), blanking the
    `trackId` cell of unavailable entries.
  - `PlaylistsWritePortImpl.add` (`tool_env_write.dart`): `PlaylistStore.addToPlaylists`
    returns counts only (`added`, `skipped`), so the adapter reads the playlist
    before the write to derive `addedTrackIds` for `DonePart` cards.
  - `PlaylistsWritePortImpl.create`: after `store.createPlaylist` succeeds, any
    follow-up lookup error is swallowed so the model is never told creation
    failed and tricked into creating a duplicate playlist.
- **Formatting, caps, and known-track extraction:**
  - List tools cap pages at `toolPageMax = 50` and serialize pipe-delimited rows
    via `joinRow` / `escapeCell` (200-rune cell clip, escaping `\`, `|`, CR, LF)
    under `toolResultMaxBytes = 16 KiB` (`listResult` binary-searches the
    fitting row prefix and emits `truncated: true` + `nextOffset`).
  - `songRowIdColumn` (`tool_rows.dart`) maps the 9 song-returning read tools to
    their track-ID column (`search_source: 0`, `browse_source: 0`, plus the 7
    library/playback tools; only those tools populate `ChatKnownTracks` for
    `[[t:ID]]` rendering). Source tools put songs only in `items`, keep
    collections/genres/tabs in their own arrays, and never emit a top-level
    `trackId` key so non-song rows never leak into `knownTrackIds`.
    `knownTrackIds` also counts the songs the app itself sent with a user
    message: chips, variable values and the variable values inside its
    `SkillPart`.
  - Per-turn write and source caps (`item_caps.dart`): `maxAddedItemsPerTurn = 200`,
    `maxRemovedItemsPerTurn = 50`, `maxSourceRunsPerTurn = 8`,
    `maxSourceRunsPerSource = 4`. `TurnItemUsage.fromParts` counts persisted
    `DonePart` and non-empty `SentPart` rows across the current turn (and
    collects rate-limited source install ids) so retries or restarts never reset
    the budget.
  - **Sent record & handle lookup (`parts.dart`, `parts_codec.dart`, `tool_env.dart`, `tool_batch.dart`, `card_results.dart`, `loop_context.dart`):**
    Source tools report what they sent via `ToolSent` (persisted as `SentPart`,
    never sent to the model: `history_turns._wirePart` drops it). Before each
    plugin script starts, the tool must await `ToolEnv.recordSent` passing the
    whole cumulative record so far (all runs and handles of the call; `state`
    is stored as `started`), and must **not** start the run when `recordSent`
    returns `false` or throws. `recordSent` deep-copies the record before any
    `await`, requires every start to carry a resolved non-empty `installId` and
    non-empty `runs`, binds the call to the first committed `installId`, and
    requires every later start to keep the exact same `installId` and strictly
    extend the committed `runs` as an ordered prefix (without deduplicating
    repeated runs); invalid or incompatible starts return `false` before
    dispatch. Valid starts write onto the `running` tool row via
    `ConversationStore.putRunningPart` (CAS on `state = 'running'`, replacing
    any prior `SentPart` for the same `callId`; oversized parts throw
    `AiStoreTooLarge` without mutating the running row, and `recordSent` treats
    `LoopStoreTooLarge` as `false` / not sent), so timeouts, thrown calls, and
    restarts (`healRunning` / `sweepAfterCrash` to `unknown`) keep the committed
    start record. After a refused start (until a later accepted start),
    finalization stores explicit `SentState.nothing` when nothing was committed
    or caps final `runs` at the committed snapshot (retaining accepted
    completion metadata and `rateLimited`). On `done` / `error`, final
    `ToolOutcome.sent` **merges** with the committed start (`mergeSentParts`)
    rather than replacing it: a conflicting `installId` keeps the committed
    record intact, and a conflicting final (empty, fewer runs, or non-matching
    prefix) keeps the committed `runs` and `rateLimited` flag. Refusals, skips,
    and unstarted failures on `online_sources` calls record an explicit
    `SentState.nothing` (when it fits in `partsJsonBytes`).
    `ToolEnv.sourceRefs()` reads `SentPart.handles` across all turns of the
    same conversation (without loading provider blobs), scoped by `installId`,
    and is called at most once per tool call.
  - **Music-source tools (`source_port.dart`, `source_info.dart`, `source_answer.dart`, `source_budget.dart`, `source_refs.dart`, `source_tools.dart`, `browse_source_tool.dart`, `source_tool_outcome.dart`, `ai/data/source_port_impl.dart` + parts):**
    - **Frozen names and arguments:** `list_sources()` (no network; returns
      `current`, `items` as `sourceId|name|state|pages` with paused retry
      seconds), `search_source(query, source?, limit?, next?)` (`query` trimmed
      1–200 Unicode code points; `limit` 1–50 default 20; no `offset`), and
      `browse_source(page, source?, ref?, trackId?, limit?, next?)` (`page`
      enum `home|genres|genre|tab|album|playlist|artist|related`; `page` enum
      and result fields may only grow). `source` resolves by install id or
      unique case-insensitive name; omitted `source` uses `OnlineSourcesView.currentId`
      and refuses with a `list_sources` hint when not `ready` (never silently
      switches, never writes `online.sources` or `plugins.streamingSlot`). A
      refusal for a paused source preserves the resolved install on
      `ToolSent(state: SentState.nothing, installId, source, rateLimited: true)`
      so the rest of the turn keeps refusing that source even if its pause timer
      expires (the next turn accepts it again); rate-limited failures use
      `"source is rate-limited, retry after N s; do not retry this turn"`, while
      user pauses stay `"source is paused ..."`. For `related`, omitted `source`
      uses the seed song's live plugin install (`status = 'remote'`,
      `dup_hidden = 0`, `sources.root` + account match); an explicit `source`
      must match. Song rows are `trackId|title|artist|album|durationSec|plays`;
      `plays` is the play count reported by the source, empty when unknown.
      `tabs` holds the `home` tabs and, on any browse page, each titled section with a
      "see all" or lazy call (duplicates dropped); both open with `page: tab`.
      Only sources that support `tab` (those with `home`) get `tabs`.
    - **App-issued handles (`source_refs.dart`):** Raw plugin ids, genre/tab
      script inputs, and `next` tokens are never exposed to or accepted from
      the model. Results issue non-numeric row-scoped handles (`a<rowId>.<n>`
      collections, `g<rowId>.<n>` genres, `t<rowId>.<n>` tabs, `n<rowId>` next)
      using `ToolEnv.callRowId` (set from `card.id` in `ToolBatch._execute`)
      and store their target metadata in `SentPart.handles`. Item handles
      resolve only within the same conversation, matching `installId`, and
      matching kind; `next` handles additionally store their origin page kind
      and target (`SourceNextOrigin`: trimmed query, collection/script value, or
      seed track id) and resolve only for the same install, page kind, and
      target (failing closed on mismatch or unknown origin). Any other value is
      refused (`ref not from a result; search again`, `SentState.nothing`)
      before any run. Flattened turns drop `SentPart`s and their handles, so the
      model searches again if needed.
    - **Sent record, per-start caps, priority-cut retries, and cancellation (`source_port_impl.dart`, `source_page_reads.dart`, `source_sent_tracker.dart`):**
      Runs go through `streamingRunClientProvider` (with Free lock wired) and
      `onlineBrowseClientProvider` with `AiRunOptions(yieldsToPriority: true,
      maxWait: 5 s, refreshAlbums: false)`. Before every `recordSent` start
      (including `music.home` first-tab fetches and priority-cut retries),
      `_SentTracker` checks the remaining per-turn (`8`) and per-source (`4`)
      allowance against the turn usage captured at tool entry plus runs already
      committed in the call, and blocks any further start once `rateLimitSeen`
      (or a rate-limit/pause outcome) has been seen — returning already-fetched
      `home` tabs without starting the first tab. `onStart` awaits
      `env.recordSent` with the cumulative `runs` prefix built from
      `request.input` (rechecking `cancelled()` and the time budget right before
      returning `true`, keeping the queue slot free of slow work); `onFinish`
      collects distinct `contactedHosts` (up to 32; full names with the plugin's
      known secrets already masked, empty with `hostsMore` when the masks could
      not be built or overflowed), carries `outcome.hostsMore`
      (and sets `hostsMore` if combined distinct hosts exceed 32) into the final
      `ToolSent` and persisted `SentPart` (`hostsMore` defaults to `false` on
      older rows), and records rate-limit state without resending `recordSent`.
      When a priority waiter cuts and the queue retries a run, the retry
      `onStart` strictly extends the committed `runs` prefix; if the retry start
      is refused (`false` or out of cap), that attempt is treated as not sent
      without erasing the earlier committed attempt, and the final record never
      double counts runs. A single 25 s elapsed-time budget starts at tool entry
      (covering source reads, settlement, and script runs), refusing starts once
      spent and passing only the remaining time to the cancel scope;
      `SourcePortImpl` polls `env.cancelled` every 250 ms to fire `RunCancel`,
      and passes a cancellation predicate into
      `OnlineTrackWriter.insertMissingCards` so cancellation during writer
      preparation or before transaction commit rolls back without writing,
      notifying, or crash reporting. Expected model/data errors (bad query
      length, URL-shaped id, `OnlineWriteRefused`, `OnlineWriteCancelled`,
      cold-provider 5 s settled-read timeout) map to short error text without
      crash reporting.
    - **Insert-at-read and expiry:** Results cap `songs + collections <= limit`
      and pre-budget all sections against `toolResultMaxBytes` (16 KiB) with
      worst-case id/handle widths (the port asks `SourceCallCtx.pickRows` how
      many rows fit) before calling
      `OnlineTrackWriter.insertMissingCards` so only kept songs are inserted
      (0-song pages do not insert; existing Library rows are untouched with no
      table notifications; `home` returns tabs + the cards of the first tab's
      non-lazy sections; album/playlist `description` is omitted and all text runs through
      `sanitizeText`). Unreferenced hidden remote rows expire via 24 h GC
      (`docs/database.md`); stale song ids return `"not found (online results
      expire after a day; search again)"`.
    - **Residual injection & account risk:** Remote titles, artist names, and
      collection names are untrusted third-party text. Although handles prevent
      forged plugin ids, `description` is dropped, `query` is shown in full on
      the card, and per-turn caps (8 total / 4 per source, counting only runs
      that name a source; stop after rate
      limit) bound outbound calls, and in `auto` mode destructive writes
      (`play_tracks`, `remove_from_queue`, `remove_from_playlist`;
      `AiTool.destructive`) require confirmation once any turn of the chat has
      read a music source or the web, prompt injection inside returned titles could still attempt to
      steer follow-up `query` strings or non-destructive Auto-mode writes
      (`queue_tracks`, `create_playlist`, `add_to_playlist`). The mark comes
      from the stored rows (`SentPart`, or `SourceUsagePart` once a turn is
      flattened), so it holds after a restart. The card says whether this turn
      (`autoAfterSource`, `autoAfterWeb`) or an earlier one
      (`autoAfterEarlierRead`) did the reading. Signed-in source
      plugins send requests with the user's configured account.
    - **Web sign-in:** the AI's own source runs never carry the plugin's
      signed-in web session. A song the AI plays or queues is the user's
      playback: `music.stream` and the automatic lyrics lookup run as for the user's
      own, with the session when it is allowed, and may count in the account's
      history on the site. The AI gets no `music.stream` answer, but `get_lyrics`
      reads the lyrics that lookup stored.

## Web search port

`web_search` (`tools/web_tools.dart`, `webToolProvider`) is built but not yet
registered by the chat engine. `ToolEnv.web` (`WebSearchPort`, `WebSearchPortImpl`) runs
the `web.search` script of one `web` plugin
([contract](plugin-host-api.md#web-scripts)), chosen at every search by
`resolveWebPlugin`: the picked one (`ai.web_plugin`), else the only one
installed; with several and none picked nothing is sent (`needsChoice`). The
query is recorded with `recordSent` before the plugin runs, and the plugin's
error message goes nowhere.

The tool takes only `query` and is offered only when asked; only then does the
system prompt tell the model to search first and to cite as `[[s:ID]]`. It returns
`{items: [{id, title, site, date, text}], total}` within 16 KiB, with ids
`w<row>.<n>` and no addresses; `title`, `site` and `text` cannot close a data
fence or a skill block. The addresses of the items sent go to `WebSourcesPart`.
Errors are fixed texts (`webSearchErrorText`). A fourth search of a turn is a
plain error, so the turn still ends with an answer; a plugin that was rate
limited in the turn is not run again in it. A refused key or a used-up quota
sets no such mark, so fixing the key and retrying works.

An older turn that called `web_search` is always sent as text
(`buildChatInput`): page text must not be read again by a turn that no longer
counts as having just read it. The stored rows and sources do not change. A
follow-up gets the earlier answer, not the snippets.

A web page can still steer the words of an answer, or one later search (3 per
message, 200 characters, shown in full on its card, sent only to the plugin the
user picked). A skill's tool picker does not list a tool that waits to be
asked for.

- A `SentPart` with a `web.search` run counts in `TurnItemUsage.webRuns`
  (`maxWebRunsPerTurn = 3`), never in the music-source counts; flattening folds
  it into `SourceUsagePart.webRuns`, and `turnReadSources` still sees the read.
- `WebSourcesPart` (on the tool row: service name, ids, titles and addresses, no
  snippets) survives flattening; a row that holds nothing else is not drawn.
- `AskedToolsPart` (on the user message) names the tools the message asks for.
- A destructive write that asks in Auto mode after a web search stores
  `autoAfterWeb`, also when the turn read a music source too.
- A confirm card with an unknown `askReason` keeps its state and shows no
  special reason.

## Sources kept from the AI

A cloud source registers `CloudSourceEntry.sharesWithAi` (default true). With
false, nothing about its songs reaches the AI. `aiSourceKinds` is the allow
list (`local`, `plugin`, registered sources that share), so an unknown kind is
refused; `runHilody` overrides `aiSourceKindsProvider` with it.

A plugin whose `plugin.json` says `metadata.aiAccess: false` is kept from the
AI too, removed or not (its row and manifest stay). `sourceKindWhere` /
`narrowingKinds` leave out its songs from everything below, library totals
included; `SourcePortImpl` leaves the source out of `sources()`, so no source
tool reaches it by id, and refuses its songs as a seed (`pluginsClosedToAi`).
A plugin source with no row in `plugins` counts as closed as well: a backup
restores the songs of a plugin without the plugin, so they come back to the AI
once it is installed again.

- Reads by the assistant go through `aiTrackLookupProvider`,
  `aiTrackSearchProvider` and `libraryOverviewReaderProvider`, never
  `trackLookupProvider` / `trackSearchProvider`. A blocked song is then "not
  found" or "(unavailable)", like a hidden one.
- What does not read through them asks `aiSourceFilterProvider`
  (`ToolEnv.aiFilter`): chips (scope ids are filtered before the 200-row cut,
  a chip with nothing left is `ChipNotForAi` and its label is not sent),
  `list_playlists` counts, the playing position and length, the queue (its
  entries, `current`, length and the playing song's place), the stats ranks,
  a selection before it is cut (`allowedForAi`) and a cut selection's total.
- While no source is kept from the AI, every statement is the unfiltered one
  (`narrowingKinds`), so it keeps its indexes.
- Known limit: a chat already held is sent again as it was. If a source that
  shared with the AI stops sharing, song names in earlier tool results and data
  of that conversation still go out with later turns. A source that never
  shared is not affected.
- "Ask AI" is dimmed with its reason when every song is blocked
  (`menuEnvForAi`, `aiBlockedTrackProvider`). AI translation and reading do not
  run on such a song ([lyrics-translation.md](lyrics-translation.md)).

**A new way of sending library data to a plugin must use one of these.**
`test/ai/data/ai_blocked_sources_test.dart` runs every registered tool over a
mixed library; a tool with required arguments has to declare them there.

## Prompt input, variables, and untrusted-data fencing

- **Byte budget (`lib/src/ai/domain/input/byte_budget.dart`):**
  `chatInputByteLimit` computes
  `min(chatMaxInputBytes (768 KiB), floor(context * 2 * 0.75) - maxOutputTokens * 2)`
  (leaving 256 KiB below the 1 MiB runtime body cap for plugin wrapping).
- **Variables & chips (`lib/src/ai/domain/variables/`):**
  - `variableValueMaxBytes = 24 KiB` per filled variable (`variable_values.dart`).
  - `FillBlocked` stops send on missing data (`FillMissing`), disabled tool
    group without `ai.var_bypass` (`FillGroupOff`), or unresolved `{{input}}`
    (`FillLeftoverInput`), leaving composer text untouched.
  - `chipScopeProvider` (`chat_providers.dart`) reads album/artist/genre/language/playlist
    context chips through public library APIs without capturing `ref`.
- **Chips named in the text (`variables/mention.dart`, `state/chat_attachments.dart`):**
  `ChatSessionController.send(text, mentions:)` takes what the text names
  (`@Divide`, `@nowplaying`, `@selected`). Each name goes to the engine as a
  marker (`{{@1}}`) it keeps as written; the app then moves each chip and its
  data to that place and sets `DataPart.display` to the name, which the bubble,
  copy, the title and history search read and which is never sent. A later
  mention of the same chip is a short `note:` data block pointing at the first.
  This relies on two things `ChatCore.prepare` does: an unknown `{{x}}` stays as
  written, and each chip is followed by its data. A send that comes back
  otherwise fails and stores nothing. So the real name of a mention travels only
  inside its data block. Text the user writes is their own: a name they edited,
  or pasted after a restart (the names are held in memory), is sent as words.
  Without `mentions`, every attached chip goes with the message, ahead of the
  text.
- **Mentions in the composer (`ui/composer/`):** the draft text is the only
  record of what the message brings; `chatAttachmentsProvider` only keeps what
  each name stands for, and keeps it after a delete or a send (except
  `@selected`), so an undo or a paste is a mention again. Typing `@` lists what
  is offered (`mention_list.dart`), "Ask AI" writes the name into the draft,
  and a backspace at the end of a name takes all of it
  (`whole_mention_delete.dart`, a formatter, so on-screen keyboards work too;
  an undo step of the same shape does the same). A name whose tool is off, or
  that the last send got no data for, is painted as a warning. The chosen
  skill is in the text too, as the leading "/name", which is not sent (see
  [ai-ui.md](ai-ui.md)).
- **Skill on the wire (`input/skill_wire.dart`):** only the latest user turn
  sends its `SkillPart` in full, before the turn's own parts:
  `<skill-{boundary} name="…">`, the content (text with `<data` and `<skill-`
  broken, values as `data` parts), `</skill-{boundary}>`, all as `text` and
  `data` parts. Older turns, and a skill with no content, send
  `[Skill "…" was used for this message]`. When the skill narrows the tools,
  the block of the latest turn ends with one line naming the tools of the
  request ("Tools for this message: a, b." or "none.") and saying no other can
  run. Trimming measures the latest turn with its block. A fixed sentence of the system prompt tells the model what
  those markers are and that a skill changes no rule, mode or tool.
- **Skill variables (`state/chat_send.dart`):** the instructions are filled at
  every send, never past a switched-off tool group (`ai.var_bypass` covers only
  what the user sends themselves). `VariableIssue.skillName` and
  `SendOversize.skillName` name the skill the value came from.
  `ConversationStore.latestUserSkill` (and `latestUserSkillProvider`) reads the
  skill of the latest user message directly, not from the message window.
- **The chosen skill (`state/chat_view/composer_skill.dart`):** `send` takes it
  itself, so every caller carries it; a failed read is `SendFailed`, never a
  send without it. The choice per conversation (`composerSkillOverridesProvider`,
  a skill or none) is in memory; without one `composerSkillProvider` follows the
  latest user message (matched by id and source), so after a restart a removed
  skill is back. A deleted or uninstalled skill reads as none. The list is
  `chatSkillsProvider`, the user's and the installed skills; an error of either
  is an error, and the next send reads both again. An accepted send stores what it sent as the choice
  unless the user chose meanwhile; `newConversation` and deleting clear it.
  A send while its chat is being closed is refused, so the text never lands in
  another chat without its skill.
- **Size check of a skill:** `ChatSessionController.send` builds the round's
  request with `buildChatInput` before storing. Too large with the skill and
  fine without it, or parts over `partsJsonBytes`, gives `SendSkillTooLarge`
  and stores nothing.
- **What shows is what is sent (`composer_skill.dart`):** `activeSkill` is the
  one rule for the field and the send; a skill switched off is none. After a
  failed read the field has no "/name", so the next send only reads again,
  writes the name and fails ("could not send"); the one after it goes.
- **Untrusted-data fence (`data_fence.dart`):** Track tags, lyrics, playlist
  names, and filled variables always travel as `DataPart` (never `TextPart`).
  `fenceText` strips C0/C1 control, bidi, and zero-width characters and breaks
  every `<data` / `</data` sequence (re-applied by `chat_input_builder.dart` on
  outbound assembly) so untrusted metadata cannot break out of the plugin's
  data fence.

- **Text cleaner (`lib/src/ai/domain/text/text_sanitizer.dart`):** `sanitizeText`
  drops controls, bidi and zero-width characters, tag characters, Hangul
  fillers and the other invisible ranges listed in its doc comment (a fixed
  list, not every invisible character). A variation selector stays only right
  after a base character, one per base; a subdivision flag emoji shows as a
  black flag.

## Skills: model and `SKILL.md` text (`lib/src/ai/domain/skills/`)

- `AiSkill.tools`: null = every enabled tool, `[]` = no tool; names the app
  does not know are kept.
- **The tool scope fails closed.** A stored list that is not a JSON array of
  strings reads as `[]` with a damaged flag (`readSkillTools`). `parseSkillMd`
  gives null only when the file has neither `allowed-tools` nor
  `metadata.hilody-tools`; a tool list it cannot read in full (bad name, over
  64 names, both keys) is an error, never cut. So is a scope key in the wrong
  place: a top-level `hilody-tools`, `allowed-tools` under `metadata`, or
  either one indented below a line that already has a value; and a scope key,
  or `metadata`, that differs in case or in `-`, `_`, `.`.
- A top-level `|` or `>` value (`+` / `-`, a comment) is read: the blank and
  indented lines after it are its text, joined to one line, and hold no keys.
  Refused on `allowed-tools`, `metadata`, a key under `metadata`, and with an
  indentation digit.
- Name, description and instructions are cleaned with `sanitizeText` before
  they are validated (`validateSkill`) and when a file is parsed
  (`removedInvisible` reports a removal).
- **Storage** (`SkillStore` on `ai_skills`, `SkillOps` above it): the store
  checks the name (case ignored) and picks a copy's suffix inside the write
  transaction. Edit and delete take the `updated_at` the form read and are
  refused as stale otherwise; `updated_at` always grows, and the slash-list
  switch leaves it. A damaged `tools_json` reads as no tools and is logged
  without skill text. `SkillWrite` tells written, name taken, stale and
  invalid apart.
- **Repository skills** (`StoreSkillRows` on `ai_store_skills`, `StoreSkillOps`
  above it) are never edited: an update replaces the row, and a removal deletes
  it. `readStoreSkill` refuses a file whose size, `sha256`, name or tool set
  differs from the catalog, or which does not say which tools it uses.
- **An update is shown first** (`skillNeedsReview`) when it adds a tool or a
  variable, or when its instructions differ and either version may change
  data. `applyReviewed` stores the pack the user saw, without a new download.
  A version no longer installed is not written back.
- A `changed` or `notFound` download refreshes the repository once and tries
  once more.

## Turn loop, storage, security gates, and crash recovery

- **Pure turn state machine (`lib/src/ai/domain/loop/chat_loop.dart`):**
  `ChatLoop.next` inspects the persisted rows of the latest turn and emits the
  next `LoopAction` (`RunModel`, `RunTools`, `AwaitConfirms`, `ExpireCards`,
  `HealRunning`, `NeedsUserTap`, `Done`). Nothing runs automatically on app
  launch (`armed: false` produces `NeedsUserTap`).
  - Rounds run at most `chatMaxToolRounds = 6` tool-enabled rounds followed by
    one final round with tools disabled.
  - Each turn caps total tool calls at `chatMaxCallsPerTurn = 24`
    (`chat_output_parser.dart`).
  - All confirmation cards of a round must resolve before any call in that round
    runs; `ToolBatch` executes allowed calls serially in model order. Hitting a
    turn item cap skips all remaining calls in the batch and ends the turn
    (`BatchEnd.limit`). A turn that ended with the item limit (any tool row in
    the turn carrying `ErrorPart(limitReachedCode)`, including after flattening
    deletes a calls-only assistant row) stays ended: `ChatLoop.next` returns
    `Done(limitReached: true)`, `TurnInspector` reports `TurnState.error` with
    the limit card, and `retry` never starts a model round or runs open calls
    (a new user message starts a new turn normally).
  - **Retry after a partial answer (`chat_input_builder.dart`):**
    `buildChatInput` drops trailing assistant messages that carry no tool
    call (the partial text of a reply cut by a provider error, or a stopped
    reply), so the request always ends with the user message or a tool
    result. Providers such as Gemini reject a request that ends with a model
    turn. The stored row and its partial text stay in the chat; only the
    request changes, and the model answers that turn again.
  - **Failed skip / result transition safety (`tool_batch.dart`, `chat_loop.dart`, `card_results.dart`, `loop_driver.dart`):**
    If a sibling skip or a result transition throws, `ToolBatch` stops the batch
    immediately (`BatchEnd.failed`, no further calls run) and the turn ends in
    `TurnState.error` (`internalErrorView`; a failing `HealRunning` transition
    also sets `internalErrorView` and goes through `_finish(TurnState.error)`).
    **Fail-closed barrier:** any tool row of the round left `unknown` or `error`
    without a `ToolResultPart` (healed from `running`, swept after a crash, or
    marked `error(too_large)` when result parts exceeded the row cap), or
    already `skipped` with `reason == 'interrupted'` / `interruptedSkippedText`
    (for instance after a partly completed restart recovery), blocks all
    remaining `allowed` siblings: `haltedRoundSkip` skips them with
    `interruptedSkippedText` (`reason: 'interrupted'`) instead of running them,
    and `_missingResultText` maps result-less `running` and `error` rows (like
    `unknown`) to unknown-result wording (never "did not run" or "The tool
    failed"). For flights started by `send`, `allow`, or `deny`,
    that barrier skip halts the turn (`haltTurn: true`); for flights started by
    `retry()`, it uses `haltTurn: false` (preserved across a wake in the same
    pump until the first model attempt) so the loop closes the remaining cards
    as interrupted and asks the model again with what happened. On a later retry
    in a halted, limited, stopped, or too-large round, open `allowed` / `pending`
    rows are still skipped first (`SkipCards` and re-check in `ToolBatch._runOne`)
    and never executed: timed-out writes that settle in grace (`done`, or plain
    `error` other than `*BeforeChange`) persist `ErrorPart(batchHaltedCode)`, and
    any row finished while `stopRequested` (`done`, `error`, or timed-out read,
    unless a higher-priority limit/halted/timeout/`*BeforeChange` marker is
    already written) — plus `ToolBatch` stop-skipped rows — persists
    `ErrorPart(batchStoppedCode)` so a fresh driver still recognizes the halt.
    `_isToolCard` checks `isLimitToolRow` (not any `ErrorPart`) so `error` tool
    rows carrying those markers stay visible as `ChatToolItem`, `ToolCard`
    renders a stray `running` row as `UnknownResultCard` with no spinner when
    `turnState != TurnState.runningTools`, `SkippedCard` maps
    `SkipReason.interrupted` (from `confirm.reason == 'interrupted'` or
    `interruptedSkippedText`, checked before `ConfirmStatus.denied`) to the
    generic skipped label with its interruption/closed reason, and
    `ConfirmCard` renders waiting Auto-mode / halted `allowed` cards as skipped
    while disabling Allow / Deny whenever Stop debt or restart recovery is
    pending (`chatCardSettlementPendingProvider`). A trailing
    `ChatTurnNoticeItem` (`TurnNoticeCard`, outside `stored_error_card.dart`)
    is derived from the newest non-flattened tool round by `turnNoticeOf` /
    `chatTurnNoticeProvider` for crash, save-failure, and failed-Stop notices.
  - **Tool timeouts and cooperative write cancellation (`tool_batch.dart`, `write_tool_base.dart`, `tool_env.dart`, `loop_context.dart`):**
    Each tool run gets a cooperative `ToolEnv.cancelled` flag (`timedOut ||
    stopRequested`) checked by `WriteTool.call` after `plan()` and before
    `execute()`. Pressing Stop cancels a write that has not started writing
    (`error`, `"not run: stopped before the change"`), while a write already in
    `execute()` finishes (up to `toolTimeout + writeGrace`). On a read timeout
    (`toolTimeout`, default 30 s), the call becomes `error` (`toolTimedOutText`)
    and any late failure is reported via `ctx.report`. On a write timeout,
    `ToolBatch` sets the cancel flag and waits up to `writeGrace` (default 5 s)
    for the call to settle: if it settles in time, the real outcome (`done` +
    `DonePart`, `error`, or `limit`) is stored so `TurnItemUsage` counts what
    changed; if still running, it becomes `unknown` (`writeTimedOutText`) and
    any late failure is reported. Either way, every later call in the batch is
    `skipped` (`writeStillRunningText`) and the turn ends `idle` with no limit
    card (`BatchEnd.halt`), unless the settled outcome is the item limit: then
    the turn ends as a limit, like any limit (`BatchEnd.limit`). When a Stop
    came before the timeout, a cancelled write keeps the stop wording. A hung
    `execute()` past the grace cannot be killed in Dart — only kept from
    running anything after it in the turn; **detached-write guard:** an
    app-scoped `DetachedWriteTracker` (`aiDetachedWritesProvider`, passed via
    `LoopEnvironment.detachedWrites`) tracks detached timed-out write futures
    across every conversation and driver disposal until each settles (value or
    error); driver `dispose()` drops only subscriptions and stops the active
    flight. While any detached write is unsettled, reads before a guarded write
    still run, and when a write reaches `ToolBatch._runOne` it is skipped with
    `writeStillRunningText` and halts the batch (`BatchEnd.halt`), so every
    later card in that batch — later reads included — is skipped with
    `writeStillRunningText`. A timed-out write that never settles blocks AI
    writes in every conversation until the app restarts (D4); the user sees each
    refused write (and later cards in its batch) as a skipped card
    (`SkippedCard`, carrying `writeStillRunningText` for the model) and the turn
    ends idle with no separate banner. The wait for the tool itself is bounded by `toolTimeout + writeGrace`
    (35 s); `stop()` / `dispose()` / `runExclusive` also wait for the store
    writes around it and, in ask mode, for a write's preview, which have no
    deadline of their own.
- **Single flight, atomic `send`, and durable Stop (`loop_driver.dart`, `flight_gate.dart`, `stop_debt.dart`, `card_answers.dart`, `model_round.dart`):**
  at most one in-flight turn; `send` / `retry` while it runs return `DriverBusy`
  (dropped, never queued). Allow and Deny are compare-and-set answers on the
  stored card (`CardAnswers.answer` distinguishes `won`, `moved`, and `failed`:
  `deny` and `expire` re-read via `openCards` only on `moved`, never on a store
  failure, and a failing `ExpireCards` step ends in `TurnState.error` with
  `internalErrorView`), so they
  work during a flight and two Allows run the tool once. **Loop progress &
  damaged-call quarantine (`tool_batch.dart`, `card_answers.dart`,
  `loop_driver.dart`):** a tool card whose call part decoded as `UnknownPart`
  (`callOf == null`) is quarantined with a state-only transition to `skipped`
  (leaving `UnknownPart` intact; model input fills `'This call did not run.'`
  via `wireTurn`, `flattenTurnIn` accepts it, and `SkippedCard` renders it) in
  `ToolBatch._trySkip`, `ToolBatch._runOne`, `CardAnswers.expire`,
  `CardAnswers.skipAllowed`, and `ConversationStore.closeOpenCards`. In
  addition, `LoopDriver._pump` computes a progress fingerprint `(action kind,
  snap.revision, sorted id:state of every latest-turn row)` for `ExpireCards`,
  `HealRunning`, `SkipCards`, and `RunTools` (excluding `AwaitConfirms` and
  `RunModel`, which is bounded by `_lostInARow`): seeing the same fingerprint
  twice in a row reports once and ends in `TurnState.error`
  (`internalErrorView`) instead of spinning. `send` closes all open
  (`pending` / `allowed`) cards with `newMessageText`, moves any stray `running`
  rows to `unknown`, and appends the user message atomically in one
  `ConversationStore.closeOpenCards` transaction (size-checking `appendUser` up
  front so failures roll back everything and report `NoticeSendFailed`; rows
  missing a `ToolCallPart` or whose encoded skip parts exceed `partsJsonBytes`
  fall back to state-only quarantine). A model round starts only via
  `ConversationStore.appendIfLatest(expectedSeq:)` in one transaction, so a
  round never starts on a transcript that moved; one lost compare re-reads, and
  a second lost compare in a row ends the turn in `error` with an error card
  (never silently). Plugin and model switches run under `runExclusive` (stop and
  await the flight first; switch cleanup skips only `allowed` cards with bare
  `stoppedByUserText` so `pending` cards stay approvable, and `runExclusive`
  preserves `TurnState.error` + `_lastView` if switch cleanup fails). A user
  Stop always wins (`FlightGate.userStopPending` is checked on every release)
  and closes all open cards + heals `running -> unknown` atomically via
  `closeOpenCards` with `stoppedByUserText`, `reason: 'stopped'`, and
  `ErrorPart(batchStoppedCode)`. A queued Stop (`_endPendingUserStop`) preserves
  the finished flight's `TurnState.error` + view when that flight ended in
  error, while a parked Stop after an older error ends `idle` when it succeeds.
  **Session-scoped Stop latch (`StopDebtTracker` / `aiStopDebtProvider`):**
  captured while `Ref` is valid (alongside `aiToolRegistryProvider`, so
  provider invalidation during an in-flight Stop never reads a disposed `Ref`) and registered synchronously with an
  ownership token when a Stop close begins (a successful close clears only its
  own token, so a stale completion cannot clear newer debt or resurrect settled
  debt). If a user Stop cannot commit (including Stop arriving during a paused
  unmarked result write or a failed prerequisite recovery read / `send` early
  return), the latch stays set across driver replacement and is enforced both
  at the top of `_pump` (every flight/kick route) and at entry points (`allow`,
  `deny`, `retry`, `applyPermission`): they retry the Stop close first and end
  in `TurnState.error` (`internalErrorView`) while it still fails without
  reaching `RunTools` or `RunModel`. Opening a conversation settles pending
  Stop debt (`recoverAfterRestart` / `settlePendingStop`) before publishing or
  inspecting the driver, and `TurnInspector` discards stale publications or
  card expiries if a flight, Stop, recovery, or Stop debt superseded its
  snapshot. `allow` / `deny` observe active and queued user Stops
  (`_stopEpoch`, `_stopClosing`, `userStopPending`) so an answer racing a
  queued or in-flight Stop never kicks a model round after a clean Stop (and
  still routes through `_pump` while debt remains). `retry` with Stop debt
  commits the Stop close; when an interrupted barrier is present it closes open
  siblings as `interrupted` and asks the model once (D4), while a Stop-only
  round ends `idle` with no model round. A failed `send` without a queued Stop
  preserves/re-kicks a queued Allow waiting on a switch. Debt clears only when
  the matching Stop close, a new `send`, or a conversation `delete` /
  `deleteAll` commits (after the store delete, before plugin log cleanup;
  restart gap: in-memory only; D5 restart recovery closes `allowed` cards after
  a restart anyway). Switching to `readOnly` denies pending or allowed write
  calls at once (`applyPermission`). A call in the final round, an unknown
  tool, or unparsed arguments gets an error result and never runs.
- **Streaming runner (`lib/src/ai/data/chat_turn_runner.dart`):**
  Runs one `PluginKind.aiChat` streaming script per round with
  `chatRunTimeout = 300 s` and manifest `chat.idleTimeoutSec`. A monotonic
  `_generation` counter drops late stream events after cancel or completion.
  Unknown `emit` event types are silently ignored.
- **Execution gate & stored refusals (`may_execute.dart`, `model_round.dart`, `conversation_store.dart`):**
  Every refusal decided at round commit is persisted directly in its terminal
  state inside the same `completeRound` transaction (never queued `allowed` and
  never re-checked later against changed library state or `maxRounds`): parser
  refusals (unoffered/unknown tool, final-round call, unparsed arguments) are
  inserted `skipped` with `refusalText`; writes that require confirmation
  (`AiPermission.ask` writes, and `AiPermission.auto` destructive writes —
  `play_tracks`, `remove_from_queue`, `remove_from_playlist` — when the turn
  already read sources via `turnReadSources(snap.turnParts)` or an earlier call
  in the same round is a source tool) run `describe` preview with current
  `turnUsage`: preview refusals are inserted `error` with the refusal text, or
  `error` + `limit_reached` when the turn item limit is hit (other non-terminal
  calls of that round are inserted `skipped` with `limitSkippedText` and the
  turn ends with the limit card), and otherwise inserted `pending` with a
  `ConfirmPart` so the existing confirm / allow / deny flow runs.
  `ToolBatch._storedRefusal` remains only as a fallback for rows stored before
  this change. Right before any `allowed` call moves `allowed -> running`
  (reads and writes alike), `mayExecute` verifies:
  1. tool exists and `tool.risk != ToolRisk.external`;
  2. writes are refused in `AiPermission.readOnly`, in `AiPermission.ask` when
     `approvedHash == null`, and in `AiPermission.auto` when `tool.destructive`
     and `turnReadSources` (any stored `SentPart` with `state != nothing` or
     flattened `SourceUsagePart` with runs > 0, in any turn of the chat, checked
     by `turnReadSources` in `item_caps.dart`) and `approvedHash == null` (`ExecRefusal.notApproved`).
     A tool with `AiTool.readsOutside` (by default every tool that is not
     built in, and the `onlineSources` group) counts as such a read: one that
     ran and reported nothing is stored as `SentPart(started)`, except a
     built-in source tool, which records every send itself; one that reports
     `ToolSent.nothing` is trusted;
  3. `tool.group` is enabled now;
  4. `RoundBinding(installId, installGeneration, model)` still matches the
     conversation's live binding (blocks calls across plugin reinstall/switch or
     model switch);
  5. for user-approved calls, `callHash(call)` (SHA-256 over canonical key-sorted
     arguments) matches `approvedHash`.
     `ConversationStore.startCall` also checks `_hasApprovalHash` inside its
     transaction whenever `permission == AiPermission.ask` or the row carries
     a `ConfirmPart`, so an `auto` row with a confirm card is gated
     identically to an `ask` row.
  6. **Approval scope (`ConfirmPart.approvedTrackIds`, `ToolEnv.approvedTrackIds`):**
     `ConfirmCard` keeps Allow disabled while `chatConfirmPreviewProvider` is
     loading (Deny stays enabled). Once the preview settles, tapping Allow
     passes every song id in the card's preview (`preview.tracks`) — the whole
     card list, including rows folded behind "+N" — through
     `allow(shownTrackIds:)` and the store persists them on
     `ConfirmPart.approvedTrackIds` (`null` for older cards or cards whose
     preview settled to `null` after a failure/refusal, leaving no extra
     restriction; `callHash` is unchanged). At run time `ToolBatch` passes the
     set into `ToolEnv`; every write tool acts only on items whose song id is
     in the set (add/play tools filter `trackIds` before library lookup in
     `resolveTracks`; remove tools keep only entries whose track id was
     approved) and reports dropped ids to the model (`notApproved`,
     `"not on the approved card"`).
  Pending confirmation cards expire after `pendingCardLifetime = 24 h`.
- **Conversation store & CAS invariants (`conversation_store.dart`, `conversation_rows.dart`):**
  - Every state transition is a compare-and-set (`UPDATE ... WHERE state = from`):
    `streaming -> {complete, stopped, error}`,
    `pending -> {allowed, skipped}`,
    `allowed -> {running, skipped}`,
    `running -> {done, error, unknown}`.
  - Store-enforced UTF-8 byte caps (`ConversationStoreLimits`, no SQL CHECK):
    `liveTextBytes = 256 KiB` (truncates with `liveTextTruncationMarker` `\n[…]`),
    `partsJsonBytes = 1 MiB`, `blobBytes = 256 KiB` (oversized provider blobs
    replaced by `oversizeBlobMarker` `{"tooLarge":true}` and flattened on
    `endTurn`; when the round has calls, the assistant row is persisted as
    `error(too_large)` with `ErrorPart('too_large')` so it survives flattening
    and `TurnInspector` / `ChatLoop` keep the turn ended in `error(too_large)`
    without retrying a model round, and any non-terminal or preview-limit
    drafts of that round are inserted directly as `skipped` with
    `tooLargeSkippedText` in the same `completeRound` transaction — pending
    writes with a denied `too_large` confirm part, too-large winning over a
    simultaneous preview limit, while non-limit terminal refusals keep their
    own outcome),
    `conversationBlobBytes = 4 MiB`. Violations mark a still-streaming message
    `error(too_large)` and throw `AiStoreTooLarge`; if another caller already
    ended the message, `completeRound` returns lost without throwing or writing.
  - `error_json` stores only `{code, kind, retryAfterSec?}` — never raw provider
    error text.
  - `changes` stream coalesces notifications once per microtask (never firing on
    `live_text` flushes).
- **Turn flattening & crash recovery (`conversation_maintenance.dart`, `chat_session.dart`, `loop_driver.dart`):**
  - `flattenTurnIn` folds the turn's source usage (total runs, per-install run
    counts, and rate-limited installs from any existing `SourceUsagePart` and
    turn `SentPart`s, without double-counting across repeated flattens) into a
    `SourceUsagePart` on that turn's user row before stripping tool call/result
    parts, `SentPart`, `provider_json`, and internal barrier markers
    (`ErrorPart(batchHaltedCode)` / `ErrorPart(batchStoppedCode)`) together
    (never leaving an orphan call without its provider blob or a blank card
    holding only a `SentPart`; a tool row left empty is deleted) while retaining
    `DonePart`, `ConfirmPart`, and `limitReachedCode` `ErrorPart` so UI cards
    and `TurnItemUsage` caps survive. `SourceUsagePart` lives on the user row,
    is never sent to the model (`history_turns._wirePart` drops it) or drawn,
    and only the latest turn's user row is read by `TurnItemUsage`
    (`loop_context.dart`), so a new user send starts a new turn with reset
    usage. If adding or updating `SourceUsagePart` on the user row would exceed
    `partsJsonBytes` or the user row is unreadable, `flattenTurnIn` still
    flattens the turn (drops provider blobs and tool call/result parts, returns
    `true`), while keeping `SentPart`s on the tool rows so usage is preserved
    without growing any row. Also refuses to flatten a turn with any live state
    (`streaming`, `pending`, `allowed`, `running`).
  - `ConversationStore.sweepAfterCrash()` runs once, on the first chat open
    (`ChatSessionController._start`): stray `streaming` rows become `stopped`
    (live text kept, capped at `liveTextBytes`, plus an `ErrorPart` with code
    `cutOffByClose`), and stray `running` tool calls become `unknown`. Provider
    blobs stay; nothing calls the model. An `unknown` write is **never**
    automatically re-executed because side effects may already have committed.
  - **Restart recovery for unstarted allowed cards (D5 / D6):** once per app run
    per conversation (`ChatSessionController._recoveredConversations`), before
    the driver is exposed for any armed action, `LoopDriver.recoverAfterRestart()`
    checks the latest round: when it has at least one unstarted `allowed` (or
    `running`) card or an interrupted barrier from a partial recovery, **all**
    open cards of that round (`allowed` and `pending`) are closed atomically in
    one transaction via `ConversationStore.closeOpenCards` as interrupted
    (`interruptedSkippedText`, `reason: 'interrupted'`, or the round's existing
    limit/too-large/halt skip wording if already set; any `running` rows of the
    conversation become `unknown`; a row missing its `ToolCallPart` or whose
    encoded skip parts exceed `partsJsonBytes` is quarantined via a state-only
    move to `skipped`, parts unchanged; any error rolls back everything). A round with only `pending` cards stays untouched so
    the user can approve or let them expire normally. Recovery succeeds when the
    transaction commits (or no close was needed); on failure, `LoopDriver` keeps
    recovery pending and ends in `TurnState.error` (`internalErrorView`), gating
    every armed operation (`retry`, `allow`, `deny`, `send`), `stop`, and
    read-only permission cleanup (`applyPermission` — the permission itself is
    persisted immediately, while `denyOpenWrites` waits behind recovery and runs
    only after recovery succeeds) so no old call can ever execute or have its
    interruption evidence erased.
