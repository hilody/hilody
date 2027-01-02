/// What the assistant's tools may touch, as ports with no Flutter and no
/// Riverpod. `data/tool_env_impl.dart` implements them on the real library,
/// playback, lyrics and history APIs; tests use fakes.
///
/// Every track id a model sends goes through [LibraryPort.visibleOf] first
/// (a hidden, missing, duplicate-hidden or not-in-the-Library online track
/// is "not found"), [LibraryPort.savableOf] for playlist / Favorites writes
/// (Library songs and non-duplicate-hidden online songs pass; excluded local
/// files stay "not found"; saving an online song puts it in the Library), or
/// [LibraryPort.playableOf] for the tools that play or queue songs (online
/// songs count, the others stay "not found").
library;

import '../../../library/domain/search/ai_source_filter.dart';
import '../conversation/parts.dart';
import 'ai_tool.dart';
import 'item_caps.dart';
import 'source_port.dart';
import 'tool_env_write.dart';
import 'web_search_port.dart';

/// One visible track as a tool answer shows it.
class TrackRow {
  const TrackRow({
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.year,
  });

  final int id;
  final String title;
  final String? artist;
  final String? album;
  final int? year;
}

/// [TrackRow] plus what only a detail read has.
class TrackDetail {
  const TrackDetail({
    required this.row,
    this.genre,
    this.language,
    this.durationMs,
  });

  final TrackRow row;
  final String? genre;
  final String? language;
  final int? durationMs;
}

/// Totals of the visible library.
class LibraryTotals {
  const LibraryTotals({
    required this.songs,
    required this.albums,
    required this.artists,
    required this.playlists,
    required this.totalDurationMs,
  });

  final int songs;
  final int albums;
  final int artists;

  /// User playlists (Favorites, saved queues and mood playlists not counted).
  final int playlists;
  final int totalDurationMs;
}

/// Track lookups and search over the library.
abstract interface class LibraryPort {
  /// Splits [ids] into visible tracks and absent ids, in input order, each id
  /// once.
  Future<({List<TrackRow> visible, List<int> absent})> visibleOf(List<int> ids);

  /// Like [visibleOf] for the play / queue tools: online songs count, a
  /// missing, hidden or duplicate-hidden one is absent.
  Future<({List<TrackRow> visible, List<int> absent})> playableOf(
    List<int> ids,
  );

  /// Like [visibleOf] for playlist / Favorites writes: Library songs and
  /// non-duplicate-hidden online songs pass; excluded local files, missing,
  /// hidden and duplicate-hidden rows stay absent. `newToLibrary` counts the
  /// returned online songs not yet in the Library.
  Future<({List<TrackRow> visible, List<int> absent, int newToLibrary})>
  savableOf(List<int> ids);

  /// Visible tracks matching [query], best first; `total` counts all matches.
  Future<({List<TrackRow> rows, int total})> search(
    String query, {
    required int offset,
    required int limit,
  });

  /// Detail of the visible tracks among [ids] (genre, language, duration) and
  /// the absent ids.
  Future<({List<TrackDetail> found, List<int> absent})> details(List<int> ids);

  /// Totals of the whole visible library.
  Future<LibraryTotals> overview();
}

/// What is loaded in the player.
class NowPlayingSnapshot {
  const NowPlayingSnapshot({
    required this.trackId,
    required this.playing,
    required this.index,
    required this.length,
    required this.positionMs,
    required this.durationMs,
  });

  /// Nothing loaded.
  static const none = NowPlayingSnapshot(
    trackId: null,
    playing: false,
    index: null,
    length: 0,
    positionMs: 0,
    durationMs: null,
  );

  final int? trackId;
  final bool playing;
  final int? index;
  final int length;
  final int positionMs;
  final int? durationMs;
}

/// One queue entry; [entryId] identifies it (the same track can be queued
/// twice).
class QueueEntryRef {
  const QueueEntryRef({required this.entryId, required this.trackId});

  final int entryId;
  final int trackId;
}

/// The queue in play order.
class QueueSnapshot {
  const QueueSnapshot({this.items = const [], this.current});

  final List<QueueEntryRef> items;

  /// Index of the loaded entry in [items], or null.
  final int? current;
}

abstract interface class PlaybackPort {
  Future<NowPlayingSnapshot> nowPlaying();
  Future<QueueSnapshot> queue();
}

/// The lyrics a track has, without ever starting an online lookup.
sealed class LyricsRead {
  const LyricsRead();
}

class LyricsFound extends LyricsRead {
  const LyricsFound({required this.lines, required this.synced});

  /// Text of each line, in order (blank lines kept as empty strings).
  final List<String> lines;
  final bool synced;
}

/// No lyrics to give: [reason] is a short English phrase for the model.
class LyricsAbsent extends LyricsRead {
  const LyricsAbsent(this.reason);

  final String reason;
}

abstract interface class LyricsPort {
  Future<LyricsRead> read(int trackId);
}

/// Time ranges of the listening stats.
enum StatsRange {
  today('today'),
  days7('7d'),
  days30('30d'),
  months6('6m'),
  year('1y'),
  all('all');

  const StatsRange(this.wire);

  final String wire;

  static StatsRange? fromWire(String wire) {
    for (final v in values) {
      if (v.wire == wire) return v;
    }
    return null;
  }
}

class StatsRow {
  const StatsRow({
    required this.rank,
    required this.track,
    required this.plays,
  });

  final int rank;
  final TrackRow track;
  final int plays;
}

abstract interface class HistoryPort {
  /// Whether the user records listening history at all.
  Future<bool> isRecording();

  /// Most played visible songs of [range], starting after [offset] rows, at
  /// most [limit]; `songs` and `plays` are the totals of the visible songs
  /// of the range.
  Future<({List<StatsRow> rows, int songs, int plays})> mostPlayed(
    StatsRange range, {
    required int offset,
    required int limit,
  });
}

class PlaylistRow {
  const PlaylistRow({
    required this.id,
    required this.name,
    required this.trackCount,
  });

  final int id;
  final String name;
  final int trackCount;
}

/// One playlist entry with its visible track.
class PlaylistEntryRow {
  const PlaylistEntryRow({required this.entryId, required this.track});

  final int entryId;
  final TrackRow track;
}

abstract interface class PlaylistsPort {
  /// Favorites (id 0) then the user playlists; saved queues and mood
  /// playlists are not listed.
  Future<List<PlaylistRow>> list();

  /// The entries of playlist [id] whose track is visible; null when no such
  /// writable playlist exists.
  Future<({String name, List<PlaylistEntryRow> entries})?> entries(int id);
}

/// App-issued source handles collected from every stored `SentPart` of the
/// conversation. A handle resolves only for the same install that issued it.
class SourceRefs {
  const SourceRefs([this._byInstall = const {}]);

  static const empty = SourceRefs();

  /// Collects handles from all [SentPart]s in [parts] in message order (a
  /// newer entry for the same `(installId, handle)` wins). Parts without an
  /// `installId` or without handles are ignored.
  factory SourceRefs.fromParts(Iterable<AiPart> parts) {
    final map = <String, Map<String, SentHandle>>{};
    for (final p in parts) {
      if (p is! SentPart) continue;
      final id = p.installId;
      if (id == null || p.handles.isEmpty) continue;
      map.putIfAbsent(id, () => <String, SentHandle>{}).addAll(p.handles);
    }
    return SourceRefs({
      for (final e in map.entries) e.key: Map.unmodifiable(e.value),
    });
  }

  final Map<String, Map<String, SentHandle>> _byInstall;

  /// The handle issued by [installId], or null when unknown or issued by
  /// another install.
  SentHandle? resolve(String installId, String handle) =>
      _byInstall[installId]?[handle];

  /// All handles issued by [installId].
  Map<String, SentHandle> ofInstall(String installId) =>
      _byInstall[installId] ?? const {};

  bool get isEmpty => _byInstall.isEmpty;
}

/// The set of ports one tool run may use.
class ToolEnv {
  const ToolEnv({
    required this.library,
    required this.playback,
    required this.lyrics,
    required this.history,
    required this.playlists,
    required this.playbackWrite,
    required this.playlistsWrite,
    required this.sources,
    this.web = const NoWebSearch(),
    this.aiFilter = const NoAiSourceFilter(),
    this.playContextLabel = 'AI assistant',
    this.turnUsage = _noUsage,
    this.cancelled = _notCancelled,
    this.approvedTrackIds,
    this.recordSent = _noRecordSent,
    this.sourceRefs = _noSourceRefs,
    this.callRowId = 0,
    this.now = DateTime.now,
  });

  final LibraryPort library;
  final PlaybackPort playback;
  final LyricsPort lyrics;
  final HistoryPort history;
  final PlaylistsPort playlists;
  final PlaybackWritePort playbackWrite;
  final PlaylistsWritePort playlistsWrite;
  final SourcePort sources;
  final WebSearchPort web;

  /// What the ports above already leave out, for what has to say so.
  final AiSourceFilter aiFilter;

  /// Localized name of the play context `play_tracks` starts. The chat
  /// session passes the l10n string; domain code cannot read it.
  final String playContextLabel;

  /// What the assistant already changed in the current user turn, read from
  /// the persisted transcript at call time. The chat session supplies it; the
  /// default says nothing was changed.
  final Future<TurnItemUsage> Function() turnUsage;

  /// Whether this tool run was cancelled (timed out or stopped). Write tools
  /// check it right before mutating.
  final bool Function() cancelled;

  /// Song ids shown on the confirmation card the user allowed; null when no
  /// preview restricted the call (auto mode, older card, or card without
  /// preview). Write tools act only on items whose song id is in this set.
  final Set<int>? approvedTrackIds;

  /// Persists the start sent record on the running tool row before a source
  /// plugin script runs (so crashes, timeouts and exceptions never hide what
  /// was sent). Pass the whole cumulative record so far (all runs and handles
  /// of this call, not only the new run; `state` is stored as `started`): every
  /// start must carry a resolved non-empty `installId` and a non-empty `runs`
  /// list, and each later start must keep the exact same `installId` and
  /// strictly extend the committed `runs` as an ordered prefix, or `recordSent`
  /// returns `false`. Returns `true` only when the call is not cancelled before
  /// or after the write and the running-row update committed; returns `false`
  /// when cancelled, invalid, oversized, or the row is no longer running. After
  /// a refused start (until a later accepted start), finalization cannot charge
  /// unaccepted runs. Callers must await this hook before invoking a runner and
  /// must not dispatch on `false` or an exception. Default returns `true`.
  final Future<bool> Function(ToolSent sent) recordSent;

  /// Conversation-wide handle lookup built from every stored `SentPart` of
  /// the conversation. Default is empty.
  final Future<SourceRefs> Function() sourceRefs;

  /// Stored message row id of the active tool call, used to scope newly issued
  /// source handles (`a<rowId>.<n>`, `n<rowId>`). Default is 0 in unit tests.
  final int callRowId;

  /// Wall clock used for tool-entry budgets. Defaults to [DateTime.now].
  final DateTime Function() now;

  ToolEnv copyWith({
    SourcePort? sources,
    WebSearchPort? web,
    String? playContextLabel,
    Future<TurnItemUsage> Function()? turnUsage,
    bool Function()? cancelled,
    Set<int>? approvedTrackIds,
    Future<bool> Function(ToolSent sent)? recordSent,
    Future<SourceRefs> Function()? sourceRefs,
    int? callRowId,
    DateTime Function()? now,
  }) => ToolEnv(
    library: library,
    playback: playback,
    lyrics: lyrics,
    history: history,
    playlists: playlists,
    playbackWrite: playbackWrite,
    playlistsWrite: playlistsWrite,
    sources: sources ?? this.sources,
    web: web ?? this.web,
    aiFilter: aiFilter,
    playContextLabel: playContextLabel ?? this.playContextLabel,
    turnUsage: turnUsage ?? this.turnUsage,
    cancelled: cancelled ?? this.cancelled,
    approvedTrackIds: approvedTrackIds ?? this.approvedTrackIds,
    recordSent: recordSent ?? this.recordSent,
    sourceRefs: sourceRefs ?? this.sourceRefs,
    callRowId: callRowId ?? this.callRowId,
    now: now ?? this.now,
  );
}

Future<TurnItemUsage> _noUsage() async => TurnItemUsage.none;

bool _notCancelled() => false;

Future<bool> _noRecordSent(ToolSent _) async => true;

Future<SourceRefs> _noSourceRefs() async => SourceRefs.empty;
