import 'package:drift/drift.dart' show Variable;
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/data/edits/track_edits_service.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/edits/track_rebuilder.dart';
import 'package:hilody/src/library/data/info/song_details_query.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/data/scan/library_passes.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/domain/scan/scan_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/library/domain/tags/track_edit_op.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/ui/info/song_info_source_specs.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/edits/plugin_track_rebuilder.dart';
import 'package:hilody/src/online/data/tracks/card_refs.dart';
import 'package:hilody/src/online/data/tracks/card_refs_watch.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/song_info/compose_song_links.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../../database/support/test_db.dart';
import '../../library/scan/support/scan_fixtures.dart';
import '../../plugins/data/store_test_support.dart';
import '../tracks/tracks_test_support.dart';
import '../../support/test_cloud_connections.dart';

typedef F = TrackEditField;

void main() {
  late AppDatabase db;
  late OnlineTrackWriter writer;
  late TrackEditsService service;
  var grouping = AlbumGrouping.defaults;
  final install = testInstallId();

  const ewf = CardRef(id: 'artist-1', name: 'Earth, Wind & Fire');
  const acdc = CardRef(id: 'artist-2', name: 'AC/DC');
  const divide = CardRef(id: 'album-1', name: 'Divide');
  const line = 'Earth, Wind & Fire, AC/DC';

  OnlineCard card({
    String title = 'Song',
    String? artist = line,
    List<CardRef> artists = const [ewf, acdc],
    CardRef? album = divide,
  }) =>
      track('t1', title: title, artist: artist, artists: artists, album: album);

  setUp(() async {
    grouping = AlbumGrouping.defaults;
    db = openTestDb();
    final rows = PluginRows(db, clock: () => 1000);
    writer = OnlineTrackWriter(
      db,
      rows,
      configOf(db, rows),
      storageOf(db),
      now: () => 1000,
      readRules: () => LibraryReadRules.defaults,
      albumGrouping: () => grouping,
    );
    await installStreaming(rows);
    final rebuilder = PluginTrackRebuilder(
      () => LibraryReadRules.defaults,
      () => grouping,
    );
    service = TrackEditsService(
      db: db,
      rebuilderOf: (_) => rebuilder,
      traitsOf: testTraitsOf,
      grouping: () => grouping,
      runLibraryPasses: (titles) =>
          runLibraryPasses(db, grouping: grouping, baseTitleKeys: titles),
      now: () => 2000,
    );
  });
  tearDown(() => db.close());

  Future<StoredTags> stored() async {
    final id = (await db.select(db.tracks).getSingle()).id;
    return (await readStoredTags(db, [id]))[id]!;
  }

  Future<List<String>> names(TrackNameTable table) async => [
    for (final n in (await stored()).namesOf(table)) n.name,
  ];
  Future<UsableTrackEdit> edit() async {
    final uid = (await stored()).track.uid;
    return (await readTrackEditsByUids(db, [uid]))[uid]! as UsableTrackEdit;
  }

  Future<CardRefs> refs() async =>
      decodeCardRefs((await stored()).details?.extraTags);

  Future<void> save(Map<F, String?> set, [Set<F> unlock = const {}]) async {
    final id = TrackId((await stored()).track.id);
    final result = await service.save([
      TrackEditOp(id, set: set, unlock: unlock),
    ]);
    expect(result.saved, [id]);
  }

  /// The row, names and details without the time of the last write.
  Future<String> image() async {
    final s = await stored();
    return [
      s.track.toJson()..remove('updatedAt'),
      for (final t in TrackNameTable.values) s.namesOf(t),
      s.details?.toJson(),
    ].toString();
  }

  /// Album refreshes also need a song the user keeps.
  Future<void> seed([OnlineCard? first]) =>
      writer.addToLibrary(install, [first ?? card()]);

  test('only a comment changed: artists and album key stay', () async {
    await seed();
    final before = await stored();
    await save({F.comment: 'Note'});
    for (final refreshed in [false, true]) {
      if (refreshed) await writer.upsertCards(install, [card()]);
      final now = await stored();
      expect(await names(TrackNameTable.artists), [ewf.name, acdc.name]);
      expect(
        (now.track.artist, now.track.albumArtistKey, now.track.albumTitleKey),
        (line, before.track.albumArtistKey, before.track.albumTitleKey),
      );
      expect(now.details!.comment, 'Note');
    }
  });

  /// The links of the song as the screens get them.
  Future<OnlineSongLinks> links({String? artistText}) async {
    final s = await stored();
    final id = TrackId(s.track.id);
    return composeSongLinks(
      song: OnlineSongKey(
        id: id,
        remote: const RemoteTrackInfo(
          sourceId: 1,
          installId: 'inst',
          locator: 't1',
        ),
        artistText: artistText ?? s.track.artist,
      ),
      state: TrackSourceState.available,
      hasArtistPage: true,
      hasAlbumPage: true,
      refs: await watchCardRefs(db, id).first,
      edited: await watchEditedArtists(db, id).first,
      liveRule: null,
      artistLocation: (_, artist) => artist,
      albumLocation: (_, album) => album,
    );
  }

  for (final edited in [false, true]) {
    test('the info page shows a linked artist row (edited: $edited)', () async {
      await seed();
      if (edited) await save({F.artist: '$line feat. X'});
      final details = (await watchSongDetails(
        db,
        TrackId((await stored()).track.id),
        traitsOf: testTraitsOf,
      ).first)!;
      final text = edited ? '$line feat. X' : line;
      expect(details.artistText, text);
      final row = onlineArtistsRow(
        lookupAppLocalizations(const Locale('en')),
        details,
        await links(artistText: details.artistText),
      );
      expect(row.pieces.map((p) => p.text).join(), text);
      expect(
        [for (final p in row.pieces) ?p.link?.location],
        [ewf.id, acdc.id],
      );
    });
  }

  test('a comma joined credit keeps its links after a save', () async {
    await seed();
    await save({F.artist: '$line feat. X'});
    expect(
      [for (final p in (await links()).artists) (p.text, p.place?.location)],
      [
        (ewf.name, ewf.id),
        (', ', null),
        (acdc.name, acdc.id),
        (' feat. X', null),
      ],
    );
  });

  test('an artist without an id gives no other name its link', () async {
    const line = 'Binz, Karik';
    await seed(
      card(
        artist: line,
        artists: const [
          CardRef(name: 'Binz'),
          CardRef(id: 'artist-2', name: 'Karik'),
        ],
      ),
    );
    await save({F.artist: 'Touliver'});
    expect((await links()).artists.map((p) => p.place), [null]);
  });

  test('a refreshed card keeps the edits and the plugin ids', () async {
    await seed();
    await save({
      F.title: 'Mine',
      F.artist: 'P & Q',
      F.album: 'My album',
      F.genre: 'Rock; Pop',
      F.composer: 'C',
      F.releaseDate: '2001-02',
      F.trackNo: '4',
      F.language: 'vi',
      F.description: 'About',
    });
    final edited = await image();
    await writer.upsertCards(install, [card(title: 'Newer')]);
    // Only the original values moved on.
    expect(await image(), edited);
    expect((await edit()).source!.title, 'Newer');

    final s = await stored();
    expect(
      (s.track.title, s.track.artist, s.track.album, s.track.year),
      ('Mine', 'P & Q', 'My album', 2001),
    );
    expect((s.track.language, s.track.languageDetected), ('vie', 0));
    expect(await names(TrackNameTable.genres), ['Rock', 'Pop']);
    final extra = decodeExtraTags(s.details!.extraTags);
    expect((extra.releaseDate, extra.description), ('2001-02', 'About'));
    expect((await refs()).artists.map((a) => a.id), ['artist-1', 'artist-2']);
    expect((await refs()).album!.id, 'album-1');
  });

  test('a save between two card refreshes holds through the second', () async {
    await seed();
    await writer.upsertCards(install, [card(title: 'First')]);
    await save({F.title: 'Mine'});
    expect((await edit()).source!.title, 'First');
    await writer.upsertCards(install, [card(title: 'Second')]);
    expect((await stored()).track.title, 'Mine');
    expect((await edit()).source!.title, 'Second');
    await save(const {}, {F.title});
    expect((await stored()).track.title, 'Second');
  });

  test('unlocking gives the newest plugin names and ids back', () async {
    await seed();
    await save({F.artist: 'Mine', F.album: 'My album', F.title: null});
    // A plugin song has no file name to show instead of a title.
    expect((await stored()).track.title, 'Song');
    const later = CardRef(id: 'album-2', name: 'Multiply');
    await writer.upsertCards(install, [
      card(artist: 'AC/DC', artists: [acdc], album: later),
    ]);
    await save(const {}, {F.artist, F.album});
    final s = await stored();
    expect((s.track.artist, s.track.album), ('AC/DC', 'Multiply'));
    // The plugin's own name is not split at the slash.
    expect(await names(TrackNameTable.artists), ['AC/DC']);
    expect((await refs()).album!.id, 'album-2');
    expect(await db.select(db.trackEdits).get(), isEmpty);
    final unlocked = await image();
    await writer.upsertCards(install, [
      card(artist: 'AC/DC', artists: [acdc], album: later),
    ]);
    expect(await image(), unlocked);
  });

  test(
    'cleared fields are null in the row, before and after a refresh',
    () async {
      await seed();
      await save({F.album: null, F.artist: null});
      for (final refreshed in [false, true]) {
        if (refreshed) await writer.upsertCards(install, [card()]);
        final t = (await stored()).track;
        expect(
          (t.album, t.albumSearch, t.albumTitleKey, t.albumBaseTitleKey),
          (null, null, null, null),
        );
        expect((t.artist, t.artistSearch), (null, null));
        expect(await names(TrackNameTable.artists), isEmpty);
        expect(await names(TrackNameTable.albumArtists), isEmpty);
      }
    },
  );

  test('browsing a plugin page keeps an edited album', () async {
    await seed();
    await save({F.album: 'My album'});
    final before = await stored();
    const later = CardRef(id: 'album-2', name: 'Multiply');
    await writer.refreshAlbums(install, [card(album: later)]);
    var s = await stored();
    expect(
      (s.track.album, s.track.albumTitleKey),
      ('My album', before.track.albumTitleKey),
    );
    expect((await refs()).album!.id, 'album-2');
    expect((await edit()).source!.album, 'Multiply');
    await save(const {}, {F.album});
    s = await stored();
    expect((s.track.album, s.track.albumTitleKey), ('Multiply', 'multiply'));
  });

  test('a new plugin album groups under an edited artist and year', () async {
    grouping = const AlbumGrouping(byYear: true);
    await seed();
    await save({F.artist: 'Mine', F.releaseDate: '1999'});
    const later = CardRef(id: 'album-2', name: 'Multiply');
    await writer.refreshAlbums(install, [card(album: later)]);
    final t = (await stored()).track;
    expect(
      (t.album, t.albumArtistKey, t.albumTitleKey, t.artist),
      ('Multiply', 'mine', 'multiply\u001Fy1999', 'Mine'),
    );
    expect(await names(TrackNameTable.albumArtists), ['Mine']);
    // The keys are the ones the library passes derive.
    await runLibraryPasses(db, grouping: grouping);
    final after = (await stored()).track;
    expect(
      (after.albumArtistKey, after.albumTitleKey),
      (t.albumArtistKey, t.albumTitleKey),
    );
  });

  test('a plugin song joining one of two albums stays in it', () async {
    await seed();
    final folder = await addScanFolder(db);
    var n = 0;
    for (final id in ['m1', 'm3']) {
      n++;
      await writeBatch(db, folder.sourceId, [
        PendingSnapshotWrite(
          PendingTrackSnapshot(
            sourceId: folder.sourceId,
            sourceUid: folder.sourceUid,
            locator: '$n.flac',
            relPath: '$n.flac',
            mtimeMs: 1,
            sizeBytes: 1,
            revision: '1:1',
            read: TagRead(
              path: '$n.flac',
              fields: TagFields(
                artists: const ['E'],
                album: 'Al',
                mbAlbumId: id,
              ),
            ),
            now: 1,
            tagsVersion: tagsPassVersion,
          ),
        ),
      ]);
    }
    await runLibraryPasses(db, grouping: grouping);
    Future<Track> plugin() => (db.select(
      db.tracks,
    )..where((t) => t.locator.equals('t1'))).getSingle();
    final target = (await (db.select(
      db.tracks,
    )..where((t) => t.locator.equals('1.flac'))).getSingle()).albumTitleKey;
    final id = TrackId((await plugin()).id);
    final ops = [
      TrackEditOp(id, set: const {F.album: 'Al', F.albumArtist: 'E'}),
    ];
    late AlbumQuestion question;
    try {
      await service.save(ops);
    } on TrackEditNeedsAlbum catch (e) {
      question = e.questions.single;
    }
    await service.save(
      ops,
      albums: {
        question.target: question.candidates
            .firstWhere((c) => c.albumId == 'm1')
            .albumId,
      },
    );
    Future<void> check() async {
      final t = await plugin();
      expect((t.albumTitleKey, t.mbAlbumId), (target, 'm1'));
    }

    await check();
    await writer.upsertCards(install, [card()]);
    await check();
    // Browsing an album page writes album columns only.
    await writer.refreshAlbums(install, [
      card(
        album: const CardRef(id: 'album-2', name: 'Deluxe'),
      ),
    ]);
    await check();
    // A row the cleanup removed comes back with the override.
    await db.customStatement(
      "UPDATE tracks SET locator = 'gone', uid = 'gone' WHERE locator = 't1'",
    );
    await writer.upsertCards(install, [card()]);
    await check();
  });

  for (final viaMembership in [false, true]) {
    test(
      'a removed plugin song with an album of its own stays apart when added '
      'again (membership: $viaMembership)',
      () async {
        await seed();
        final folder = await addScanFolder(db);
        for (final id in ['m1', 'm3']) {
          await writeBatch(db, folder.sourceId, [
            PendingSnapshotWrite(
              PendingTrackSnapshot(
                sourceId: folder.sourceId,
                sourceUid: folder.sourceUid,
                locator: '$id.flac',
                relPath: '$id.flac',
                mtimeMs: 1,
                sizeBytes: 1,
                revision: '1:1',
                read: TagRead(
                  path: '$id.flac',
                  fields: TagFields(
                    artists: const ['E'],
                    album: 'Al',
                    mbAlbumId: id,
                  ),
                ),
                now: 1,
                tagsVersion: tagsPassVersion,
              ),
            ),
          ]);
        }
        await runLibraryPasses(db, grouping: grouping);
        Future<Track> at(String locator) => (db.select(
          db.tracks,
        )..where((t) => t.locator.equals(locator))).getSingle();
        final ops = [
          TrackEditOp(
            TrackId((await at('t1')).id),
            set: const {F.album: 'Al', F.albumArtist: 'E'},
          ),
        ];
        late AlbumQuestion question;
        try {
          await service.save(ops);
        } on TrackEditNeedsAlbum catch (e) {
          question = e.questions.single;
        }
        await service.save(ops, albums: {question.target: null});
        final own = (await at('t1')).albumTitleKey!;
        // The song goes and only one other album of the name is left.
        await db.customStatement('PRAGMA foreign_keys = OFF');
        for (final table in [
          'track_details',
          for (final t in TrackNameTable.values) t.table,
          'tracks',
        ]) {
          await db.customStatement(
            'DELETE FROM $table WHERE ${table == 'tracks' ? 'id' : 'track_id'} '
            "IN (SELECT id FROM tracks WHERE locator IN ('t1', 'm3.flac'))",
          );
        }
        await db.customStatement('PRAGMA foreign_keys = ON');
        await runLibraryPasses(db, grouping: grouping);
        expect((await at('m1.flac')).albumTitleKey, 'al');

        if (viaMembership) {
          final ids = await writer.insertMissingCards(install, [card()]);
          await MembershipRepository(
            db,
            grouping: () => grouping,
          ).addRemote(ids, 3000);
        } else {
          await writer.addToLibrary(install, [card()]);
        }
        expect(
          [(await at('m1.flac')).albumTitleKey, (await at('t1')).albumTitleKey],
          ['al${albumKeySeparator}mm1', own],
        );
      },
    );
  }

  test('a various artists edit has the same key after a refresh', () async {
    // The key of such an album also holds the folder part of the id.
    final nested = track('set/t1', title: 'Song', artist: 'A', album: divide);
    await seed(nested);
    await save({F.albumArtist: 'Various Artists'});
    final key = (await stored()).track.albumArtistKey;
    expect(key, matches(RegExp(r'/[0-9a-f]+$')));
    await writer.upsertCards(install, [nested]);
    expect((await stored()).track.albumArtistKey, key);
    expect(await names(TrackNameTable.albumArtists), isEmpty);
  });

  test('a sparse card never records edited values as originals', () async {
    await seed();
    await save({F.artist: 'Mine', F.album: 'My album'});
    await writer.upsertCards(install, [
      card(title: 'Newer', artist: null, artists: const [], album: null),
    ]);
    final known = (await edit()).source!;
    expect(
      (known.title, known.artistText, known.album),
      ('Newer', line, 'Divide'),
    );
    expect(known.artists, [ewf.name, acdc.name]);

    await db.customUpdate(
      'UPDATE track_edits SET source = NULL',
      updates: {db.trackEdits},
    );
    await writer.upsertCards(install, [
      card(title: 'Newer', artist: null, artists: const [], album: null),
    ]);
    expect((await edit()).source, isNull);
    final t = (await stored()).track;
    expect((t.title, t.artist, t.album), ('Newer', 'Mine', 'My album'));
    await writer.upsertCards(install, [card()]);
    expect((await edit()).source!.artistText, line);
  });

  test('taking back a field whose original was never stored marks nothing '
      'for a read', () async {
    await seed();
    await save({F.comment: 'Mine'});
    // Non-default values, so that a mark for a read would show.
    await db.customUpdate(
      "UPDATE tracks SET tags_version = 7, revision = 'r1'",
      updates: {db.tracks},
    );
    await db.customUpdate(
      'UPDATE track_edits SET source = NULL',
      updates: {db.trackEdits},
    );
    await save(const {}, {F.comment});
    final t = (await stored()).track;
    expect((t.tagsVersion, t.revision), (7, 'r1'));
  });

  for (final insertOnly in [true, false]) {
    test('a song the cleanup removed has its edits on its first write '
        '(insert only: $insertOnly)', () async {
      await writer.upsertCards(install, [card()]);
      final old = (await stored()).track;
      await upsertTrackEdit(
        db,
        trackUid: old.uid,
        edits: TrackEdits({
          F.title: 'Saved',
          F.genre: 'Rock',
          F.comment: 'Note',
          F.description: 'About',
        }),
        sourceKind: TrackEditSourceKind.plugin,
        now: 1,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      expect(await collectOrphanTracks(db, now: now), 1);
      if (insertOnly) {
        await writer.insertMissingCards(install, [card()]);
      } else {
        await writer.upsertCards(install, [card()]);
      }
      final s = await stored();
      expect((s.track.uid, s.track.title), (old.uid, 'Saved'));
      expect(s.track.id, isNot(old.id));
      expect(await names(TrackNameTable.genres), ['Rock']);
      expect(await names(TrackNameTable.artists), [ewf.name, acdc.name]);
      expect(s.details!.comment, 'Note');
      expect(decodeExtraTags(s.details!.extraTags).description, 'About');
      expect((await refs()).album!.id, 'album-1');
      expect((await edit()).source!.title, 'Song');
    });
  }

  for (final insertOnly in [true, false]) {
    test('a removed song added again from a sparse card keeps the originals '
        '(insert only: $insertOnly)', () async {
      await seed();
      await save({F.artist: 'Mine', F.album: 'My album'});
      final source = (await edit()).source;
      // Out of the Library, then collected; the edits stay.
      await db.customUpdate(
        'UPDATE tracks SET in_library = 0',
        updates: {db.tracks},
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      expect(await collectOrphanTracks(db, now: now), 1);
      final sparse = card(artist: null, artists: const [], album: null);
      if (insertOnly) {
        await writer.insertMissingCards(install, [sparse]);
      } else {
        await writer.upsertCards(install, [sparse]);
      }
      expect((await edit()).source, source);
      final t = (await stored()).track;
      expect((t.artist, t.album), ('Mine', 'My album'));

      // A full card still replaces them.
      await writer.upsertCards(install, [
        card(artist: 'AC/DC', artists: [acdc]),
      ]);
      expect((await edit()).source!.artists, ['AC/DC']);
    });
  }

  for (final insertOnly in [true, false]) {
    test('a removed song added again from a card with ids and no artist text '
        'stores the new ids (insert only: $insertOnly)', () async {
      await seed();
      await save({F.artist: 'Mine'});
      final source = (await edit()).source;
      await db.customUpdate(
        'UPDATE tracks SET in_library = 0',
        updates: {db.tracks},
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      expect(await collectOrphanTracks(db, now: now), 1);
      const renamed = CardRef(id: 'artist-9', name: 'New name');
      final bare = card(artist: null, artists: const [renamed]);
      if (insertOnly) {
        await writer.insertMissingCards(install, [bare]);
      } else {
        await writer.upsertCards(install, [bare]);
      }
      expect([for (final a in (await refs()).artists) a.id], ['artist-9']);
      expect((await edit()).source!.artistText, source!.artistText);
    });
  }

  test('details of another version are left alone', () async {
    await seed();
    const foreign = '{"v":9,"x":1}';
    await db.customUpdate(
      'UPDATE track_details SET extra_tags = ?',
      variables: [Variable.withString(foreign)],
      updates: {db.trackDetails},
    );
    await save({F.description: 'About'});
    await writer.upsertCards(install, [card()]);
    expect((await stored()).details!.extraTags, foreign);
  });

  test('a song outside the Library is not edited', () async {
    await writer.upsertCards(install, [card()]);
    final id = TrackId((await stored()).track.id);
    final result = await service.save([
      TrackEditOp(id, set: {F.title: 'Mine'}),
    ]);
    expect(result.skipped, {id: TrackEditSkip.notInLibrary});
  });
}
