import 'package:drift/drift.dart' show Value;

import '../../../database/database.dart' hide TrackEdits;
import '../../../library/data/edits/track_rebuilder.dart';
import '../../../library/domain/scan/album_grouping.dart';
import '../../../library/domain/scan/read_rules.dart';
import '../../../library/domain/tags/track_edits.dart';
import '../../../media/domain/library_keys.dart';
import '../tracks/card_refs.dart' show canWriteCardRefs;
import 'card_edits.dart';

/// Rebuilds plugin songs the way `OnlineTrackWriter` writes their cards. The
/// artist and album ids in `extra_tags` always stay the plugin's own.
class PluginTrackRebuilder implements TrackRebuilder {
  const PluginTrackRebuilder(this._readRules, this._grouping);

  final LibraryReadRules Function() _readRules;
  final AlbumGrouping Function() _grouping;

  @override
  TrackSource capture(StoredTags stored) => pluginTrackSource(
    title: stored.track.title,
    artists: stored.namesOf(TrackNameTable.artists),
    artistText: stored.track.artist,
    album: stored.track.album,
    detectedLanguage: stored.track.languageDetected == 1
        ? stored.track.language
        : null,
  );

  @override
  (String?, String?) albumBaseKeys(StoredTags stored, TrackSource base) {
    final row = applyCardEdits(
      const TracksCompanion(),
      base: base,
      edits: const TrackEdits.empty(),
      rules: _readRules(),
      grouping: _grouping(),
      sourceId: stored.track.sourceId,
      locator: stored.track.locator,
    ).row;
    return (row.albumBaseArtistKey.value, row.albumBaseTitleKey.value);
  }

  @override
  Future<void> rebuild(
    AppDatabase db,
    List<TrackRebuild> items, {
    required int now,
  }) async {
    final rules = _readRules();
    final grouping = _grouping();
    final names = <TrackNamesEntry>[];
    for (final item in items) {
      final track = item.stored.track;
      final language = languageKey(item.base.detectedLanguage);
      final edited = applyCardEdits(
        TracksCompanion(
          language: Value(language),
          languageDetected: Value(language == null ? 0 : 1),
          updatedAt: Value(now),
        ),
        base: item.base,
        edits: item.edits,
        rules: rules,
        grouping: grouping,
        sourceId: track.sourceId,
        locator: track.locator,
      );
      final extraTags = item.stored.details?.extraTags;
      await writeRebuiltTrack(
        db,
        item.stored,
        columns: edited.row,
        comment: editedCardComment(item.edits),
        extraTags: canWriteCardRefs(extraTags)
            ? editedCardExtraTags(extraTags, item.edits)
            : extraTags,
      );
      names.add((trackId: track.id, names: edited.names, fresh: false));
    }
    await writeRebuiltNames(db, names);
  }
}
