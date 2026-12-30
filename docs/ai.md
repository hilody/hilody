# AI chat engine

Read when modifying the AI chat domain model, settings, the engine contract,
tool ports, message input, conversation store, or crash recovery. Covers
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
| `ai.tools.<group>` | `true` | 12 per-group privacy switches (`AiToolGroup`, including `online_sources`) |
| `ai.var_bypass` | `false` | Allows prompt variables to read from a disabled tool group |
| `ai.auto_ask` | `true` | Shows confirmation dialog before enabling `auto` permission |
| `ai.last_plugin` | `null` | Last-used `ai-chat` plugin `installId` |
| `ai.prompts` | builtin list | Prompt templates in display order; unreadable items kept as `PromptTemplate.unknown` |

## Chat engine

The app declares the engine contract (`ChatCore` and `ChatDriver`,
`lib/src/ai/domain/chat_core.dart`; their doc comments list what an engine
must guarantee) and registers none itself: the chat engine is registered by an
extension, through `ExtensionRegistry.addOverride` on `chatCoreProvider`.
Without one the app has no AI chat
([ai-ui.md](ai-ui.md#a-build-without-a-chat-engine)). The engine gives the
tools and runs the turns; it reaches the store, the model and the library only
through what the app passes in (`LoopStore`, `ModelRoundRunner`,
`LoopEnvironment`, `loop_ports.dart`). Tests of the app use a stand-in
(`test/ai/support/stand_in_chat_core.dart`).

## Tools, privacy groups, and ports

`aiToolRegistryProvider` (`lib/src/ai/state/chat_providers.dart`) holds the
tools of the engine's `toolProviders`. A tool is an `AiTool`
(`lib/src/ai/domain/tools/ai_tool.dart`); its `group` is the privacy switch in
AI Settings (`tool_groups.dart`), and `risk`, `destructive` and `readsOutside`
say what it needs from the user. The app knows these names (labels, cards,
result rows, the tool lists of skills):

| `AiToolGroup` (`ai.tools.<key>`) | Read | Write |
|---|---|---|
| `now_playing` | `get_now_playing` | |
| `queue` | `get_queue` | |
| `library_search` | `search_library`, `get_library_overview` | |
| `lyrics` | `get_lyrics` | |
| `track_info` | `get_track_info` | |
| `listening_stats` | `get_listening_stats` | |
| `playlists` | `list_playlists`, `get_playlist_tracks` | |
| `online_sources` | `list_sources`, `search_source`, `browse_source` | |
| `play_control` | | `play_tracks` |
| `queue_edit` | | `queue_tracks`, `remove_from_queue` |
| `playlist_create` | | `create_playlist` |
| `playlist_edit` | | `add_to_playlist`, `remove_from_playlist` |

- **Ports (`ToolEnv`, `lib/src/ai/data/tool_env_*.dart`):**
  - `playableOf` vs `savableOf` vs `visibleOf`: what is played or queued (the
    now-playing and queue tools, variables and chip too) resolves through
    `playableOf` (`forPlay: true`), so online songs outside the Library stay
    addressable. Saving to a playlist or Favorites resolves through `savableOf`
    (`forSave: true`, SQL `savableTrackWhere`: `lib = 1 OR (status = 'remote'
    AND dup_hidden = 0)`): saving an online song puts it in the Library
    (`in_library = 1`, `lib = 1` via the `playlist_entries_library_*`
    triggers), and `ToolPreview.newToLibrary` counts those for the confirm
    card. Removing from a playlist, lyrics and library reads stay on
    `visibleOf`.
  - `PlaylistsWritePortImpl.add` reads the playlist before the write to report
    the added song ids for `DonePart` cards. `create` swallows an error of a
    lookup after the playlist was created, so the model is never told creation
    failed.
- **Results and caps:**
  - List results are pipe-delimited rows (`joinRow` / `escapeCell`, 200-rune
    cell clip) under `toolResultMaxBytes = 16 KiB` (`tool_rows.dart`).
  - `songRowIdColumn` maps each song-returning tool to its track-id column;
    only those make a song known for `[[t:ID]]` rendering, with the songs the
    app sent with a user message (chips, variable values).
  - Per-turn write and source caps: `item_caps.dart`. `TurnItemUsage` counts
    the stored `DonePart` and `SentPart` rows of the turn, so a retry or a
    restart never resets them.
- **Sent record:** a source tool tells what it sent through
  `ToolEnv.recordSent` before each plugin run and `ToolSent` in its outcome
  (the rules are on `ToolEnv.recordSent`). The record is stored as a
  `SentPart` on the tool row and is never sent to the model.
- **Music sources (`source_port.dart`, `ai/data/source_port_impl.dart` and
  parts):** runs go through `streamingRunClientProvider` (with the Free lock)
  and `onlineBrowseClientProvider` with
  `AiRunOptions(yieldsToPriority: true, maxWait: 5 s, refreshAlbums: false)`.
  A run that a priority caller cuts is retried only if its start is still
  accepted. The port polls `env.cancelled` to cancel the run, and a cancelled
  insert rolls back without writing or notifying. It asks
  `SourceCallCtx.pickRows` how many rows fit before
  `OnlineTrackWriter.insertMissingCards`, so only kept songs are inserted;
  unreferenced hidden remote rows expire after 24 h
  ([database.md](database.md)). Titles and names from a source are untrusted
  text. The assistant's own source runs never carry the plugin's signed-in web
  session; a song it plays or queues is the user's playback, with the session
  when allowed.

## Sources kept from the AI

A cloud source registers `CloudSourceEntry.sharesWithAi` (default true). With
false, nothing about its songs reaches the AI. `aiSourceKinds` is the allow
list (`local`, `plugin`, registered sources that share), so an unknown kind is
refused; `runHilody` overrides `aiSourceKindsProvider` with it.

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
`test/ai/data/ai_blocked_sources_test.dart` checks the ports over a mixed
library; add the new way there.

## Message input, variables, and untrusted data

- **Variables & chips (`lib/src/ai/domain/variables/`):** `ChatCore.prepare`
  turns the text, chips and skill into the parts to store, or says why it
  cannot (`SendResult`; `fill_issue.dart`: missing data, a switched-off tool
  group without `ai.var_bypass`, an unresolved `{{input}}`). Nothing is stored
  then and the composer text stays. `chipScopeProvider` (`chat_providers.dart`)
  reads album/artist/genre/language/playlist chips through public library APIs
  without capturing `ref`.
- **Untrusted data:** track tags, lyrics, playlist names, source results and
  filled variables always travel as `DataPart`, never `TextPart`.
- **Skill variables:** the instructions are filled at every send, never past a
  switched-off tool group (`ai.var_bypass` covers only what the user sends
  themselves). `VariableIssue.skillName` and `SendOversize.skillName` name the
  skill the value came from. `ConversationStore.latestUserSkill` (and
  `latestUserSkillProvider`) reads the skill of the latest user message
  directly, not from the message window.
- **The chosen skill (`state/chat_view/composer_skill.dart`):** `send` takes it
  itself, so every caller carries it; a failed read is `SendFailed`, never a
  send without it. The choice per conversation (`composerSkillOverridesProvider`,
  a skill or none) is in memory; without one `composerSkillProvider` follows the
  latest user message (matched by id and source), so after a restart a removed
  skill is back. A deleted or uninstalled skill reads as none. The list is
  `chatSkillsProvider`, the user's and the installed skills; an error of either
  is an error, and the next send reads both again. An accepted send stores what
  it sent as the choice unless the user chose meanwhile; `newConversation` and
  deleting clear it. A send while its chat is being closed is refused, so the
  text never lands in another chat without its skill.
- **Size of a skill:** too large with the skill gives `SendSkillTooLarge` and
  stores nothing.
- **What shows is what is sent (`composer_skill.dart`):** `activeSkill` is the
  one rule for the chip and the send; a skill switched off is none. After a
  failed read the chip is empty, so the next send only reads again, shows the
  skill and fails ("could not send"); the one after it goes.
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

## Turns, storage, and crash recovery

- **Turn state:** `TurnState` (`loop_state.dart`). One driver runs the open
  conversation; `ChatDriver`'s doc comments give its commands. A user Stop that
  cannot be written yet stays in `aiStopDebtProvider` (`StopDebtTracker`), and
  a write that outlives its time limit stays in `aiDetachedWritesProvider`
  (`DetachedWriteTracker`); both live as long as the app, and the driver
  records in them.
- **Streaming runner (`lib/src/ai/data/chat_turn_runner.dart`):** runs one
  `PluginKind.aiChat` streaming script per round with `chatRunTimeout = 300 s`
  and the manifest's `chat.idleTimeoutSec`. A monotonic `_generation` counter
  drops late stream events after cancel or completion. Unknown `emit` event
  types are ignored.
- **Conversation store (`conversation_store.dart`, `conversation_rows.dart`,
  behind `LoopStore`):**
  - Every state transition is a compare-and-set (`UPDATE ... WHERE state = from`):
    `streaming -> {complete, stopped, error}`, `pending -> {allowed, skipped}`,
    `allowed -> {running, skipped}`, `running -> {done, error, unknown}`.
  - `startCall` refuses a write while the chat is read-only, and in ask mode or
    on a confirmed card without a stored approval hash.
  - Store-enforced UTF-8 byte caps (`ConversationStoreLimits`, no SQL CHECK):
    `liveTextBytes = 256 KiB` (truncated with `liveTextTruncationMarker`),
    `partsJsonBytes = 1 MiB`, `blobBytes = 256 KiB` (an oversized provider blob
    is replaced by `oversizeBlobMarker` and flattened on `endTurn`),
    `conversationBlobBytes = 4 MiB`. Violations mark a still-streaming message
    `error(too_large)` and throw `AiStoreTooLarge`.
  - `error_json` stores only `{code, kind, retryAfterSec?}`, never raw provider
    error text.
  - `changes` coalesces notifications once per microtask (never firing on
    `live_text` flushes).
- **Flattening and crash recovery (`conversation_maintenance.dart`,
  `chat_session.dart`):**
  - `flattenTurnIn` drops provider blobs and tool call and result parts of a
    finished turn, keeping `DonePart`, `ConfirmPart` and limit errors for the
    cards, and folding source usage into a `SourceUsagePart` on the turn's user
    row so the caps survive. A turn with a live row is not flattened.
  - `ConversationStore.sweepAfterCrash()` runs once, on the first chat open:
    stray `streaming` rows become `stopped` (live text kept, with the
    `cutOffByClose` error) and stray `running` tool calls become `unknown`.
    Nothing calls the model. An `unknown` write is never run again by itself,
    as its effects may already have happened.
  - `ChatDriver.recover` runs once per app run per conversation, before the
    first action; what it closes it closes in one transaction
    (`ConversationStore.closeOpenCards`).
