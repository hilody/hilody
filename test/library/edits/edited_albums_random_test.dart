import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/data/edits/track_edits_service.dart';
import 'package:hilody/src/library/data/edits/track_rebuilder.dart';
import 'package:hilody/src/library/data/scan/album_resolve_pass.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/scan_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/track_edit_op.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';
import '../scan/support/scan_fixtures.dart';
import '../../support/test_cloud_connections.dart';

typedef F = TrackEditField;

/// Libraries to try; `--dart-define=LIBRARIES=2000` for a longer run.
const _libraries = int.fromEnvironment('LIBRARIES', defaultValue: 120);

void main() {
  test(
    'random saves keep albums apart, follow answers and can be taken back',
    () async {
      // 2177: a song going back counts when albums are split.
      for (final seed in [for (var i = 0; i < _libraries; i++) i, 2177]) {
        await _Library(seed).run();
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

/// The album a song belongs to before ids split it.
(String, String, int?)? _target(Track t, AlbumGrouping g) =>
    t.albumBaseTitleKey == null
    ? null
    : (t.albumArtistKey ?? '', t.albumBaseTitleKey!, g.byYear ? t.year : null);

(String?, String?) _key(Track t) => (t.albumArtistKey, t.albumTitleKey);

class _Library {
  _Library(this.seed)
    : r = Random(seed),
      grouping = AlbumGrouping(byAlbumArtist: seed % 4 < 2, byYear: seed.isOdd);

  final int seed;
  final Random r;
  final AlbumGrouping grouping;
  final db = openTestDb();
  final ids = <int>[];
  final log = <String>[];
  late final TrackEditsService service;

  T pick<T>(List<T> l) => l[r.nextInt(l.length)];

  String get _trace =>
      'seed $seed byYear=${grouping.byYear} '
              'byAlbumArtist=${grouping.byAlbumArtist}\n${log.join('\n')}'
          .replaceAll(albumKeySeparator, '|');

  void check(bool ok, String what) {
    if (!ok) fail('$what\n$_trace');
  }

  Future<Map<int, Track>> rows() async => {
    for (final t in await db.select(db.tracks).get()) t.id: t,
  };

  Future<Map<int, String>> images() async => {
    for (final e in (await readStoredTags(db, ids)).entries)
      e.key: [
        e.value.track.toJson()..remove('updatedAt'),
        for (final t in TrackNameTable.values) e.value.namesOf(t),
        e.value.details?.comment,
        e.value.details?.extraTags,
      ].toString(),
  };

  Future<void> addSongs() async {
    final folder = await addScanFolder(db);
    // Some libraries hold songs of one artist in folders of their own, where
    // only ids and years tell albums apart; the others mix folder albums in.
    final loose = seed % 3 == 0;
    final count = 5 + r.nextInt(4);
    for (var i = 0; i < count; i++) {
      // Album O holds the songs that move into N together, in another year.
      final album = pick(['N', 'N', 'N', 'O', 'O', 'P']);
      final fields = TagFields(
        title: 't$i',
        artists: [
          loose ? pick(['A', 'B', 'C']) : 'A',
        ],
        albumArtists: loose ? const [] : ['A'],
        album: album,
        mbAlbumId: album == 'N'
            ? pick(['m1', 'm2', 'm1', 'm2', 'm3', null])
            : pick(['m5', 'm5', 'm6', null, null]),
        year: album == 'N'
            ? pick([2001, 2001, 2001, 2002, null])
            : pick([2003, 2003, 2001]),
        durationMs: 1000,
      );
      final path = '${loose ? pick(['d', 'e']) : 'f$i'}/$i.flac';
      final written = await writeBatch(db, folder.sourceId, [
        PendingSnapshotWrite(
          PendingTrackSnapshot(
            sourceId: folder.sourceId,
            sourceUid: folder.sourceUid,
            locator: path,
            relPath: path,
            mtimeMs: 10,
            sizeBytes: 100,
            revision: '10:100',
            read: TagRead(path: path, fields: fields),
            now: 1000,
            tagsVersion: tagsPassVersion,
          ),
        ),
      ]);
      ids.add(written.snapshotIds.single);
      log.add(
        'song ${ids.last} $path ${fields.artists} ${fields.albumArtists} '
        'album=$album id=${fields.mbAlbumId} year=${fields.year}',
      );
    }
    await albumResolvePass(db, grouping: grouping);
  }

  Future<void> run() async {
    await addSongs();
    final originals = await rows();
    final startImages = await images();
    service = TrackEditsService(
      db: db,
      rebuilderOf: (_) => const TagTrackRebuilder(_rules),
      grouping: () => grouping,
      traitsOf: testTraitsOf,
      runLibraryPasses: (_) async {},
      now: () => 9000 + log.length,
    );
    for (var step = 0; step < 6; step++) {
      await save(randomOps(await rows(), step), originals);
    }
    await save([
      for (final id in ids) TrackEditOp(TrackId(id), unlock: F.values.toSet()),
    ], originals);
    final end = await images();
    for (final id in ids) {
      check(end[id] == startImages[id], 'song $id is not as it started');
    }
    check((await db.select(db.trackEdits).get()).isEmpty, 'edits are left');
    await db.close();
  }

  List<TrackEditOp> randomOps(Map<int, Track> now, int step) {
    final album = pick(['N', 'N', 'N', 'O', 'P', 'Q']);
    final year = pick(['2001', '2002', '2003']);
    final shuffled = [...ids]..shuffle(r);
    final ops = {
      for (final id in shuffled.take(1 + r.nextInt(3)))
        id: switch (r.nextInt(10)) {
          < 4 => TrackEditOp(
            TrackId(id),
            set: {F.album: album, if (r.nextInt(3) == 0) F.releaseDate: year},
          ),
          4 => TrackEditOp(TrackId(id), set: {F.releaseDate: year}),
          5 => TrackEditOp(
            TrackId(id),
            set: {
              F.artist: pick(['A', 'B', 'Z']),
              F.album: album,
            },
          ),
          6 => TrackEditOp(TrackId(id), set: {F.comment: 'c$step'}),
          7 => TrackEditOp(TrackId(id), unlock: {F.album}),
          _ => TrackEditOp(TrackId(id), unlock: F.values.toSet()),
        },
    };
    // A whole album moves at once, or goes back while others move in.
    if (r.nextInt(3) == 0) {
      final from = pick(['O', 'P', 'Q']);
      for (final t in now.values) {
        if (t.album == from) {
          ops[t.id] = TrackEditOp(TrackId(t.id), set: {F.album: 'N'});
        }
      }
    }
    return ops.values.toList();
  }

  Future<void> save(List<TrackEditOp> ops, Map<int, Track> originals) async {
    final before = await rows();
    final answers = <AlbumKey, String?>{};
    final chosen = <(AlbumQuestion, AlbumCandidate?)>[];
    log.add(
      'save ${[for (final o in ops) '${o.trackId.value}: '
            'set ${o.set} unlock ${o.unlock.map((f) => f.name)}']}',
    );
    while (true) {
      try {
        await service.save(ops, albums: answers);
        break;
      } on TrackEditNeedsAlbum catch (e) {
        for (final q in e.questions) {
          check(!answers.containsKey(q.target), 'asks again');
          check(
            q.candidates.length > 1 &&
                q.candidates.map((c) => c.albumId).toSet().length ==
                    q.candidates.length,
            'candidates cannot be told apart',
          );
          final c = pick<AlbumCandidate?>([null, ...q.candidates]);
          answers[q.target] = c?.albumId;
          chosen.add((q, c));
          log.add('  answer for ${q.trackIds}: ${c?.albumId}');
        }
      }
    }
    final after = await rows();
    log.add(
      '  -> ${[for (final t in after.values) '${t.id}:${t.album}/${t.year}/'
            '${t.mbAlbumId}/${t.albumArtistKey}/${t.albumTitleKey}']}',
    );
    check(
      (await albumResolvePass(db, grouping: grouping)).tracksUpdated == 0,
      'the keys are not those of a fresh pass',
    );
    (String, String, int?)? target(Map<int, Track> m, int id) =>
        _target(m[id]!, grouping);
    final moved = {
      for (final id in ids)
        if (target(before, id) != target(after, id)) id,
    };
    final saved = {for (final o in ops) o.trackId.value};
    bool back(int id) => target(after, id) == target(originals, id);
    for (final id in ids) {
      if (!moved.contains(id)) {
        check(
          before[id]!.mbAlbumId == after[id]!.mbAlbumId,
          'song $id did not move but its id changed',
        );
      } else if (back(id)) {
        check(
          after[id]!.mbAlbumId == originals[id]!.mbAlbumId,
          'song $id went back without its id',
        );
      }
    }
    for (final a in ids) {
      for (final b in ids) {
        if (a >= b) continue;
        final stayed =
            !moved.contains(a) &&
            !moved.contains(b) &&
            target(before, a) == target(before, b) &&
            _key(before[a]!) != _key(before[b]!);
        final returned =
            moved.contains(a) &&
            back(a) &&
            back(b) &&
            target(originals, a) == target(originals, b) &&
            _key(originals[a]!) != _key(originals[b]!);
        if (!(stayed || returned) || _key(after[a]!) != _key(after[b]!)) {
          continue;
        }
        // Only a song without an id may pull the two together that the save
        // did not move there itself: one already there, one the folder
        // grouping brought, or one going back to having none.
        check(
          after.values.any(
            (t) =>
                t.mbAlbumId == null &&
                t.albumArtistKey == after[a]!.albumArtistKey &&
                t.albumBaseTitleKey == after[a]!.albumBaseTitleKey &&
                (!saved.contains(t.id) || !moved.contains(t.id) || back(t.id)),
          ),
          'songs $a and $b were merged',
        );
      }
    }
    for (final (q, c) in chosen) {
      final joined = {for (final t in q.trackIds) _key(after[t.value]!)};
      check(joined.length == 1, 'one answer, several albums');
      final others = [
        for (final t in after.values)
          if (_key(t) == joined.single && !q.trackIds.contains(TrackId(t.id)))
            t.id,
      ];
      check(
        c == null
            ? others.isEmpty
            : _key(after[c.coverTrackId.value]!) == joined.single,
        'the answer was not followed for ${q.trackIds}',
      );
    }
  }
}

LibraryReadRules _rules() => LibraryReadRules.defaults;
