import 'package:drift/drift.dart' show Variable;

import '../../../database/app_database.dart';
import '../../../database/tables.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/lyrics_content_hash.dart';
import '../../domain/online/lyrics_candidate.dart';
import '../../domain/online/source_item.dart';
import '../../domain/online/online_lyrics_ref.dart';
import '../../domain/online/online_text.dart';
import '../lyrics_choice_store.dart';
import '../lyrics_parse_jobs.dart';
import '../reading/ruby_json_codec.dart';
import 'online_cache_store.dart';
import 'own_source_store.dart';
import 'pin_store.dart';
import 'reject_store.dart';
import 'store_result.dart';

typedef PrepareLyricsPayload = Future<PreparedLyricsPayload?> Function({
  required String? syncedText,
  required String? plainText,
  required bool instrumental,
  required String? romanizedText,
  required String? romanizedLanguage,
  required String? rubyJson,
  required IsolateRunner run,
});

/// What the user does with online lyrics. Every write is database-only (the
/// text was fetched before; no network inside a transaction). The lookup
/// reacts to the rows: a deleted cache row makes the playing track look the
/// song up again.
class OnlineLyricsCommands {
  OnlineLyricsCommands({
    required this.db,
    required this.pins,
    required this.cache,
    required this.rejects,
    required this.now,
    required this.shownOnline,
    required this.cacheKeyOf,
    required this.onRejected,
    required this.playingOf,
    this.run = runInIsolate,
    this.prepare = prepareLyricsPayload,
  });

  final AppDatabase db;
  final PinStore pins;
  final OnlineCacheStore cache;
  final RejectStore rejects;

  /// Milliseconds since the epoch.
  final int Function() now;

  /// The online source of what [TrackId] shows now, or null.
  final OnlineLyricsRef? Function(TrackId) shownOnline;

  /// The online cache key under which [providerId] answered for the track: the
  /// item key for the track's own source, the tag key for a lyrics plugin;
  /// null when the track has none.
  final String? Function(TrackId, String providerId) cacheKeyOf;

  /// Called with the track once a result was refused: its lookup, if any,
  /// goes on with what is left.
  final void Function(TrackId track) onRejected;

  /// The track's own source (its item and the source's name), or null. Read
  /// at the start of a call, before any await: the modal that calls closes in
  /// the same turn.
  final ({SourceItem item, String name})? Function(TrackId) playingOf;
  final IsolateRunner run;
  final PrepareLyricsPayload prepare;

  /// "Dùng bản này": keeps [result] (its lyrics already fetched) for [track]
  /// and drops a `file` choice, so the kept copy shows.
  Future<StoreResult> keep(
    TrackId track,
    LyricsCandidate result, {
    required String providerName,
  }) async {
    final body = result.body;
    if (body == null || !body.isUsable) return StoreResult.notStored;
    final prepared = await prepare(
      syncedText: body.syncedLrc,
      plainText: body.plain,
      instrumental: body.instrumental,
      romanizedText: body.romanizedText,
      romanizedLanguage: body.romanizedLanguage,
      rubyJson: encodeReadingRubyJson(body.reading),
      run: run,
    );
    if (prepared == null) return StoreResult.notStored;
    return db.transaction(() async {
      final stored = await pins.put(
        track,
        providerId: result.providerId,
        providerName: providerName,
        remoteId: result.remoteId,
        remoteDurationMs: result.duration?.inMilliseconds,
        prepared: prepared,
        now: now(),
      );
      if (stored == StoreResult.stored) await _dropFileChoice(track);
      return stored;
    });
  }

  /// "Giữ bản này": keeps the automatically found copy that [track] shows.
  Future<StoreResult> keepAuto(TrackId track) async {
    final shown = shownOnline(track);
    final key = shown == null ? null : cacheKeyOf(track, shown.providerId);
    if (shown == null || key == null || shown.how != OnlineHow.auto) {
      return StoreResult.notStored;
    }
    final initial = await _cacheRow(key, shown.providerId);
    if (initial == null ||
        initial.status != OnlineLyricsStatus.found ||
        initial.remoteId != shown.remoteId) {
      return StoreResult.notStored;
    }
    final prepared = await prepare(
      syncedText: initial.syncedText,
      plainText: initial.plainText,
      instrumental: initial.instrumental,
      romanizedText: initial.romanizedText,
      romanizedLanguage: initial.romanizedLanguage,
      rubyJson: initial.rubyJson,
      run: run,
    );
    if (prepared == null) return StoreResult.notStored;
    return db.transaction(() async {
      final row = await _cacheRow(key, shown.providerId);
      if (row == null ||
          row.status != OnlineLyricsStatus.found ||
          row.remoteId != shown.remoteId ||
          !_sameCachePayload(row, initial)) {
        return StoreResult.notStored;
      }
      final stored = await pins.put(
        track,
        providerId: shown.providerId,
        providerName: shown.providerName,
        remoteId: row.remoteId!,
        remoteDurationMs: row.remoteDurationMs,
        prepared: prepared,
        now: now(),
      );
      if (stored == StoreResult.stored) await _dropFileChoice(track);
      return stored;
    });
  }

  /// "Dùng lời của nguồn": keeps the cached lyrics of the track's own source
  /// (no run) and drops any choice of the track (off or file), so they show.
  /// If neither cache read finds a found row and the kept copy matches this
  /// source item, only the choice goes. A found row that disappears between
  /// reads cancels the operation.
  Future<StoreResult> keepPlaying(TrackId track) async {
    final own = playingOf(track);
    if (own == null) return StoreResult.notStored;
    final (:item, :name) = own;
    final initial = await _cacheRow(item.cacheKey, item.installId);
    final prepared =
        initial != null && initial.status == OnlineLyricsStatus.found
        ? await prepare(
            syncedText: initial.syncedText,
            plainText: initial.plainText,
            instrumental: initial.instrumental,
            romanizedText: initial.romanizedText,
            romanizedLanguage: initial.romanizedLanguage,
            rubyJson: initial.rubyJson,
            run: run,
          )
        : null;
    return db.transaction(() async {
      final row = await _cacheRow(item.cacheKey, item.installId);
      final found = row != null && row.status == OnlineLyricsStatus.found;
      if (!found) {
        if (initial?.status == OnlineLyricsStatus.found) {
          return StoreResult.notStored;
        }
        final pin = await pins.read(track);
        if (pin?.providerId == item.installId && pin?.remoteId == item.itemId) {
          await clearLyricsChoice(db, track);
          return StoreResult.stored;
        }
        return StoreResult.notStored;
      }
      if (initial == null ||
          prepared == null ||
          !_sameCachePayload(row, initial)) {
        return StoreResult.notStored;
      }
      final stored = await pins.put(
        track,
        providerId: item.installId,
        providerName: name,
        remoteId: item.itemId,
        remoteDurationMs: row.remoteDurationMs,
        prepared: prepared,
        now: now(),
      );
      if (stored == StoreResult.stored) await clearLyricsChoice(db, track);
      return stored;
    });
  }

  /// What the track's pin, rejects and choice were: compare with [storePlaying].
  Future<PlayingChoiceSnapshot> snapshotChoice(TrackId track) async {
    final pin = await pins.read(track);
    final choice = await db
        .customSelect(
          'SELECT mode, updated_at FROM track_lyrics_choices '
          'WHERE track_id = ?',
          variables: [Variable.withInt(track.value)],
        )
        .getSingleOrNull();
    return PlayingChoiceSnapshot(
      pin,
      await rejects.list(track),
      choice == null
          ? null
          : (choice.read<String>('mode'), choice.read<int>('updated_at')),
    );
  }

  /// Writes the answer of the track's own source in ONE transaction: the
  /// cache row (found, or a miss when [body] is null, unusable or too large;
  /// the rule of the automatic job) and, when [use] and the track's pin and
  /// choice still are [since] and no refusal added since refuses this item or
  /// this text, the kept copy and the end of any choice.
  Future<PlayingStore> storePlaying(
    TrackId track,
    SourceItem item,
    String name,
    LyricsBody? body, {
    required bool use,
    required PlayingChoiceSnapshot since,
  }) async {
    // Validate and hash off the transaction (large text goes to the parse
    // runner).
    final prepared = body == null || !body.isUsable
        ? null
        : await prepare(
            syncedText: body.syncedLrc,
            plainText: body.plain,
            instrumental: body.instrumental,
            romanizedText: body.romanizedText,
            romanizedLanguage: body.romanizedLanguage,
            rubyJson: encodeReadingRubyJson(body.reading),
            run: run,
          );
    final hash = use && prepared != null
        ? await _runHashOnlineText(run, prepared.syncedText, prepared.plainText)
        : null;
    return db.transaction(() async {
      final at = now();
      if (prepared == null ||
          !await storeOwnFound(
            cache,
            item,
            null,
            now: at,
            prepared: prepared,
          )) {
        await putOwnMiss(cache, item, now: at);
        return PlayingStore.missed;
      }
      if (!use) return PlayingStore.cached;
      final current = await snapshotChoice(track);
      if (current.pin != since.pin || current.choice != since.choice) {
        return PlayingStore.cached;
      }
      // A refusal made while the run went wins when it names this item or this
      // text; one of another text, or one from before the tap, does not block.
      for (final r in current.rejects) {
        if (since.rejects.contains(r)) continue;
        final sameItem =
            r.providerId == item.installId && r.remoteId == item.itemId;
        final sameText = hash != null && r.contentHash == hash;
        if (sameItem || sameText) return PlayingStore.cached;
      }
      final stored = await pins.put(
        track,
        providerId: item.installId,
        providerName: name,
        remoteId: item.itemId,
        prepared: prepared,
        now: at,
      );
      if (stored != StoreResult.stored) return PlayingStore.cached;
      await clearLyricsChoice(db, track);
      return PlayingStore.used;
    });
  }

  /// "Không đúng bài": refuses the online copy [track] shows (by id and by
  /// text), drops it (the cache row of a lyrics plugin, and the kept copy when
  /// that is the one shown) and lets the lookup go on with the next candidate.
  /// Writes nothing when the kept copy is no longer the one shown.
  Future<StoreResult> reject(TrackId track) async {
    final shown = shownOnline(track);
    final key = shown == null ? null : cacheKeyOf(track, shown.providerId);
    if (shown == null || key == null) return StoreResult.notStored;
    // The text is read first so the hash is computed off the transaction.
    final String? syncedText;
    final String? plainText;
    LyricsPinRow? initial;
    if (shown.how == OnlineHow.kept) {
      initial = await pins.read(track);
      if (initial == null ||
          initial.providerId != shown.providerId ||
          initial.remoteId != shown.remoteId) {
        return StoreResult.notStored;
      }
      syncedText = initial.syncedText;
      plainText = initial.plainText;
    } else {
      // A row of another result gives no hash: the refusal goes by id alone.
      var row = await _cacheRow(key, shown.providerId);
      if (row?.remoteId != shown.remoteId) row = null;
      syncedText = row?.syncedText;
      plainText = row?.plainText;
    }
    final hash = await _runHashOnlineText(run, syncedText, plainText);
    final result = await db.transaction(() async {
      // A copy kept while the hash ran stays.
      if (initial != null && await pins.read(track) != initial) {
        return StoreResult.notStored;
      }
      final added = await rejects.add(
        track,
        providerId: shown.providerId,
        remoteId: shown.remoteId,
        contentHash: hash,
        now: now(),
      );
      // The track's own source keeps its row: it closes that source for the
      // track, and the modal can still offer the lyrics.
      if (!shown.fromPlaying) {
        final cached = await _cacheRow(key, shown.providerId);
        if (cached != null && cached.remoteId == shown.remoteId) {
          await cache.deleteRow(key, shown.providerId);
        }
      }
      if (shown.how == OnlineHow.kept) await pins.clear(track);
      return added;
    });
    if (result == StoreResult.stored) onRejected(track);
    return result;
  }

  /// "Lời trong file": the file's lyrics win over a kept online copy.
  Future<void> useFile(TrackId track) => setLyricsFile(db, track, now: now());

  /// Back to automatic selection.
  Future<void> useOnline(TrackId track) => clearLyricsChoice(db, track);

  Future<void> _dropFileChoice(TrackId track) async {
    final row = await db
        .customSelect(
          'SELECT mode FROM track_lyrics_choices WHERE track_id = ?',
          variables: [Variable.withInt(track.value)],
        )
        .getSingleOrNull();
    if (row?.read<String>('mode') == lyricsModeFile) {
      await clearLyricsChoice(db, track);
    }
  }

  Future<OnlineLyricsRow?> _cacheRow(String key, String providerId) async {
    final rows = await cache.readFresh(key, now: now());
    for (final row in rows) {
      if (row.providerId == providerId) return row;
    }
    return null;
  }
}

bool _sameCachePayload(OnlineLyricsRow a, OnlineLyricsRow b) =>
    a.remoteId == b.remoteId &&
    a.syncedText == b.syncedText &&
    a.plainText == b.plainText &&
    a.instrumental == b.instrumental &&
    a.romanizedText == b.romanizedText &&
    a.romanizedLanguage == b.romanizedLanguage &&
    a.rubyJson == b.rubyJson;

// Top-level so Isolate.run never captures `OnlineLyricsCommands` (`this`),
// which holds the database and Riverpod callbacks.
String? _hashOnlineText(String? synced, String? plain) {
  final text = parseOnlineText(synced: synced, plain: plain);
  return text == null ? null : lyricsContentHash(text.lines);
}

Future<String?> _runHashOnlineText(
  IsolateRunner run,
  String? synced,
  String? plain,
) {
  final size = (synced?.length ?? 0) + (plain?.length ?? 0);
  return size > lyricsIsolateThreshold
      ? run(() => _hashOnlineText(synced, plain))
      : Future.value(_hashOnlineText(synced, plain));
}

/// What [OnlineLyricsCommands.storePlaying] did.
enum PlayingStore {
  /// Cached, kept for the track and any choice dropped.
  used,

  /// Cached only: the copy was not to be used, or the user chose meanwhile.
  cached,

  /// The source has no usable lyrics: a miss was cached.
  missed,
}

/// The kept copy, the refusals and the choice of a track at one moment.
class PlayingChoiceSnapshot {
  const PlayingChoiceSnapshot(this.pin, this.rejects, this.choice);

  final LyricsPinRow? pin;
  final List<LyricsRejectRow> rejects;

  /// Mode and update time of the choice row.
  final (String, int)? choice;
}
