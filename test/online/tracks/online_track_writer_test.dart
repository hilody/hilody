import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/library/data/browse/album_artist_queries.dart';
import 'package:hilody/src/library/data/browse/genre_language_queries.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/data/scan/library_passes.dart';
import 'package:hilody/src/library/data/scan/title_language.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/title_language.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/card_refs.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_store.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../../support/async_settle.dart';
import '../../database/support/test_db.dart';
import '../../plugins/data/store_test_support.dart';
import 'tracks_test_support.dart';

/// A config store that runs [before] ahead of every read: the writer reads
/// it after the plugin row and before its transaction.
class _RacingConfig extends PluginConfigStore {
  _RacingConfig(super.db, super.rows);

  Future<void> Function()? before;

  @override
  Future<PluginConfigData> read(String installId) async {
    final run = before;
    before = null;
    await run?.call();
    return super.read(installId);
  }
}

class _Detector implements TitleLanguageDetector {
  final calls = <List<String>>[];
  bool fail = false;

  @override
  Future<List<String?>> detect(List<String> titles) async {
    calls.add(titles);
    if (fail) throw StateError('unavailable');
    return [for (final title in titles) title == 'Bellyache' ? 'eng' : null];
  }
}

void main() {
  late _Detector detector;
  late LibraryReadRules rules;
  late AlbumGrouping grouping;
  late AppDatabase db;
  late PluginRows rows;
  late OnlineTrackWriter writer;
  var clock = 1000;
  final id = testInstallId();

  setUp(() async {
    clock = 1000;
    detector = _Detector();
    rules = LibraryReadRules.defaults;
    grouping = AlbumGrouping.defaults;
    db = openTestDb();
    rows = PluginRows(db, clock: () => clock);
    writer = OnlineTrackWriter(
      db,
      rows,
      configOf(db, rows),
      storageOf(db),
      detector: detector,
      readRules: () => rules,
      albumGrouping: () => grouping,
      now: () => clock,
    );
  });

  test('a favorite and its track are written together', () async {
    await installStreaming(rows);
    await db.customStatement(
      'CREATE TRIGGER no_favorite BEFORE INSERT ON playlist_entries '
      "BEGIN SELECT RAISE(ABORT, 'no'); END",
    );
    await expectLater(writer.favorite(id, track('a')), throwsA(anything));
    expect(await db.select(db.tracks).get(), isEmpty);
    await db.customStatement('DROP TRIGGER no_favorite');
    // True only the first time: the song is in the Library after it.
    expect(await writer.favorite(id, track('a')), isTrue);
    expect(await writer.favorite(id, track('a')), isFalse);
    expect(await db.select(db.playlistEntries).get(), hasLength(1));
  });
  tearDown(() => db.close());

  Future<Map<String, Object?>> trackRow(int trackId) async =>
      (await db
              .customSelect(
                'SELECT * FROM tracks WHERE id = ?',
                variables: [Variable<int>(trackId)],
              )
              .getSingle())
          .data;

  test('the longest id is stored whole, with a uid a backup takes', () async {
    await installStreaming(rows);
    final long = '😀' * 256;
    final ids = await writer.upsertCards(id, [track(long)]);
    final row = await trackRow(ids.single.value);
    expect(row['rel_path'], long);
    // The backup refuses a uid over 200 characters: it holds a hash, not the id.
    expect((row['uid']! as String).length, lessThanOrEqualTo(200));
    expect(await writer.upsertCards(id, [track(long)]), ids);
  });

  test(
    'all three tabs see names and language only during membership',
    () async {
      await installStreaming(rows);
      final card = track(
        'a',
        title: 'Bellyache',
        artist: 'Billie Eilish',
        album: const CardRef(name: 'dont smile at me'),
      );
      final ids = await writer.upsertCards(id, [card]);
      Future<void> hidden() async {
        expect(await albumSummaries(db), isEmpty);
        expect(await artistSummaries(db), isEmpty);
        expect(await languageSummaries(db), isEmpty);
      }

      await hidden();
      final row = await trackRow(ids.single.value);
      expect(row['language'], 'eng');
      expect(row['language_detected'], 1);
      expect(
        (await db.select(db.trackAlbumArtists).getSingle()).artistName,
        'Billie Eilish',
      );
      clock = 2000;
      expect(await writer.addToLibrary(id, [card, card]), (
        added: 1,
        already: 0,
        notRemote: 0,
      ));
      expect((await albumSummaries(db)).single.title, 'dont smile at me');
      expect((await albumSummaries(db)).single.addedAt, 2000);
      expect((await artistSummaries(db)).single.name, 'Billie Eilish');
      expect((await languageSummaries(db)).single.code, 'eng');
      await MembershipRepository(db).removeRemote(ids, 3000);
      await hidden();
    },
  );

  test('refresh replaces structured names, keeps sparse credits and recomputes owners', () async {
    await installStreaming(rows);
    await writer.upsertCards(id, [
      track(
        'a',
        artist: 'Old',
        album: const CardRef(name: 'Record'),
      ),
    ]);
    final cards = [
      track(
        'a',
        artist: 'Display',
        artists: const [
          CardRef(name: 'One; Two'),
          CardRef(name: 'Three'),
        ],
      ),
    ];
    await writer.upsertCards(id, cards);
    await writer.upsertCards(id, [track('a')]);
    final credits = await db.select(db.trackArtists).get();
    expect(
      credits.map((a) => (a.artistName, a.position)),
      unorderedEquals([('One; Two', 0), ('Three', 1)]),
    );
    expect(
      (await db.select(db.trackAlbumArtists).getSingle()).artistName,
      'One; Two',
    );
    rules = LibraryReadRules(separators: ['~']);
    await writer.upsertCards(id, [track('a', artist: 'New ~ Guest')]);
    expect(
      (await db.select(db.trackArtists).get()).map((a) => a.artistName),
      unorderedEquals(['New', 'Guest']),
    );
    expect((await db.select(db.tracks).getSingle()).albumArtistKey, 'new');
  });

  test('album grouping switches apply on write and refresh, matching runLibraryPasses', () async {
    await installStreaming(rows);
    grouping = const AlbumGrouping(byAlbumArtist: false, byYear: true);
    await writer.addToLibrary(id, [
      track(
        'dir/a',
        artists: const [CardRef(name: 'Alpha')],
        album: const CardRef(name: 'Shared'),
      ),
      track('dir/b', artist: 'Beta'),
    ]);
    await writer.refreshAlbums(id, [
      track('dir/b', album: const CardRef(name: 'Shared')),
    ]);

    final stored = await db.select(db.tracks).get();
    final expectedTitle = albumTitleKeyWith(
      baseTitleKey: 'shared',
      byYear: true,
    );
    expect(
      {for (final r in stored) r.locator: r.albumBaseArtistKey},
      {'dir/a': 'alpha', 'dir/b': 'beta'},
    );
    expect(
      {for (final r in stored) r.locator: r.albumBaseTitleKey},
      {'dir/a': 'shared', 'dir/b': 'shared'},
    );
    expect(
      {for (final r in stored) r.locator: r.albumArtistKey},
      {'dir/a': '', 'dir/b': ''},
    );
    expect(
      {for (final r in stored) r.locator: r.albumTitleKey},
      {'dir/a': expectedTitle, 'dir/b': expectedTitle},
    );
    // Both tracks collapse into one album while byAlbumArtist is off.
    expect((await albumSummaries(db)).length, 1);

    // Matching runLibraryPasses is a no-op; toggling back restores base keys
    // without applying R1 folder grouping to online tracks.
    final same = await runLibraryPasses(db, grouping: grouping);
    expect(same.tracksUpdated, 0);
    expect(same.ownersUpdated, 0);

    final restored = await runLibraryPasses(db);
    expect(restored.tracksUpdated, 2);
    final after = await db.select(db.tracks).get();
    expect(
      {for (final r in after) r.locator: r.albumArtistKey},
      {'dir/a': 'alpha', 'dir/b': 'beta'},
    );
    expect((await albumSummaries(db)).length, 2);
  });

  test(
    'failed detection preserves language until a successful unsure result',
    () async {
      await installStreaming(rows);
      await writer.upsertCards(id, [track('a', title: 'Bellyache')]);
      detector.fail = true;
      final cards = [track('a', title: 'Unknown')];
      await writer.upsertCards(id, cards);
      final saved = await db.select(db.tracks).getSingle();
      expect(saved.title, 'Unknown');
      expect(saved.language, 'eng');
      expect(saved.languageDetected, 1);
      detector.fail = false;
      await writer.upsertCards(id, cards);
      final unsure = await db.select(db.tracks).getSingle();
      expect(unsure.language, isNull);
      expect(unsure.languageDetected, 0);
    },
  );

  test('failed native chunks preserve only their own languages', () async {
    await installStreaming(rows);
    final cards = [
      for (var i = 0; i < 501; i++) track('song$i', title: 'Bellyache'),
    ];
    await writer.addToLibrary(id, cards);
    final native = OnlineTrackWriter(
      db,
      rows,
      configOf(db, rows),
      storageOf(db),
      detector: RustTitleLanguageDetector(
        batch: ({required titles}) async {
          if (titles.length == 500) throw const FormatException('unavailable');
          return List<String?>.filled(titles.length, null);
        },
      ),
    );
    await native.addToLibrary(id, cards);
    final tracks = await db.select(db.tracks).get();
    expect(
      tracks.where((t) => t.language == 'eng' && t.languageDetected == 1),
      hasLength(500),
    );
    expect(tracks.singleWhere((t) => t.language == null).locator, 'song500');
  });

  test('a card with 300 artists keeps the first 50 credits', () async {
    await installStreaming(rows);
    await writer.upsertCards(id, [
      track(
        'many',
        artists: [for (var i = 0; i < 300; i++) CardRef(name: 'Artist $i')],
      ),
    ]);
    final credits = await db.select(db.trackArtists).get();
    expect(
      {for (final c in credits) c.position: c.artistName},
      {for (var i = 0; i < 50; i++) i: 'Artist $i'},
    );
  });

  test(
    'tag-only skips detection and detector failure still saves the song',
    () async {
      await installStreaming(rows);
      final cards = [track('a', title: 'Bellyache')];
      await writer.upsertCards(id, cards);
      rules = LibraryReadRules(languageSource: LanguageSource.tagOnly);
      await writer.upsertCards(id, cards);
      expect(detector.calls, [
        ['Bellyache'],
      ]);
      final row = await db.select(db.tracks).getSingle();
      expect(row.language, isNull);
      expect(row.languageDetected, 0);
      rules = LibraryReadRules.defaults;
      detector.fail = true;
      expect((await writer.addToLibrary(id, cards)).added, 1);
      expect(detector.calls, hasLength(2));
      expect((await db.select(db.tracks).getSingle()).language, isNull);
    },
  );

  test(
    'detector failure logs a warning with error type only and still saves',
    () async {
      await installStreaming(rows);
      detector.fail = true;
      final records = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(sub.cancel);

      final ids = await writer.upsertCards(id, [
        track('a', title: 'Secret Song Title'),
      ]);
      expect(ids, hasLength(1));
      final warnings = records.where((r) => r.level == Level.WARNING).toList();
      expect(warnings, isNotEmpty);
      expect(
        warnings.last.message,
        contains('title language failed: StateError'),
      );
      expect(warnings.last.message, isNot(contains('Secret Song Title')));
    },
  );

  test(
    'library add accepts 1000 cards and preserves dates on repeated saves',
    () async {
      await installStreaming(rows);
      final cards = [
        for (var i = 0; i < 1000; i++) track('song$i', artist: 'A; B'),
      ];
      expect((await writer.addToLibrary(id, cards)).added, 1000);
      expect(await db.select(db.trackArtists).get(), hasLength(2000));
      clock = 2500;
      expect(await writer.addToLibrary(id, [cards.last]), (
        added: 0,
        already: 1,
        notRemote: 0,
      ));
      final last = await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals('song999'))).getSingle();
      expect(last.addedAt, 1000);
      expect(last.updatedAt, 2500);
    },
  );

  test('library add enforces the playlist cap and rolls snapshots back if adding fails', () async {
    await installStreaming(rows);
    await expectLater(
      writer.addToLibrary(id, List.filled(1001, track('a'))),
      throwsArgumentError,
    );
    await db.customStatement(
      "CREATE TRIGGER refuse_add BEFORE UPDATE OF in_library ON tracks BEGIN SELECT RAISE(ABORT, 'refuse'); END",
    );
    await expectLater(
      writer.addToLibrary(id, [track('a', artist: 'New')]),
      throwsConstraint('refuse'),
    );
    expect(await db.select(db.tracks).get(), isEmpty);
    expect(await db.select(db.trackArtists).get(), isEmpty);
  });

  group('upsertCards', () {
    test(
      'writes aligned remote rows with no format and only supplied credits',
      () async {
        await installStreaming(rows);
        final ids = await writer.upsertCards(id, [
          track('a1', title: 'Blinding Lights', artist: 'The Weeknd'),
          track('b2', title: 'Shape of You'),
          track(
            'c3',
            title: 'Levitating',
            duration: const Duration(seconds: 203),
          ),
        ]);
        expect(ids, hasLength(3));
        expect({for (final t in ids) t.value}, hasLength(3));
        final first = await trackRow(ids[0].value);
        final second = await trackRow(ids[1].value);
        final third = await trackRow(ids[2].value);
        expect(first['locator'], 'a1');
        expect(second['locator'], 'b2');
        expect(third['locator'], 'c3');
        for (final r in [first, second, third]) {
          expect(r['status'], 'remote');
          expect(r['rel_path'], r['locator']);
          expect(r['codec'], isNull);
          expect(r['title_search'], isNotEmpty);
        }
        expect(first['artist'], 'The Weeknd');
        expect(third['duration_ms'], 203000);
        final credit = await db.select(db.trackArtists).getSingle();
        expect(credit.trackId, ids.first.value);
        expect(credit.artistName, 'The Weeknd');
      },
    );

    test(
      'a second write updates the title, keeps added_at and artist',
      () async {
        await installStreaming(rows);
        final first = await writer.upsertCards(id, [
          track('a1', title: 'Old', artist: 'The Weeknd'),
        ]);
        clock = 2000;
        final second = await writer.upsertCards(id, [
          track('a1', title: 'New'),
        ]);
        expect(second, first);
        final r = await trackRow(first.single.value);
        expect(r['title'], 'New');
        expect(r['title_search'], 'new');
        expect(r['artist'], 'The Weeknd');
        expect(r['added_at'], 1000);
        expect(r['updated_at'], 2000);
      },
    );

    test('a repeated card id writes one row holding both cards', () async {
      await installStreaming(rows);
      final ids = await writer.upsertCards(id, [
        track(
          'dup',
          artist: null,
          duration: const Duration(seconds: 200),
          title: 'First',
        ),
        track('other'),
        track('dup', artist: 'Ed Sheeran', title: 'Second'),
      ]);
      expect(ids[0], ids[2]);
      expect(ids[1], isNot(ids[0]));
      expect((await counts(db)).tracks, 2);
      final r = await trackRow(ids[0].value);
      expect(r['title'], 'Second');
      expect(r['artist'], 'Ed Sheeran');
      expect(r['duration_ms'], 200000);
    });

    test('an album card writes the album and its keys together', () async {
      await installStreaming(rows);
      final ids = await writer.upsertCards(id, [
        track(
          'a1',
          artist: 'Ed Sheeran',
          album: const CardRef(name: 'Divide'),
        ),
      ]);
      final r = await trackRow(ids.single.value);
      expect(r['album'], 'Divide');
      expect(r['album_title_key'], 'divide');
      expect(r['album_artist_key'], 'ed sheeran');
    });

    test(
      'a library track keeps the latest album across sparse cards',
      () async {
        await installStreaming(rows);
        final sparse = track('a1', artist: 'Ed Sheeran');
        await writer.addToLibrary(id, [sparse]);
        final initial = await db.select(db.tracks).getSingle();
        expect(initial.album, isNull);
        expect(initial.albumSearch, isNull);
        expect(initial.albumTitleKey, isNull);
        expect(initial.albumArtistKey, isNull);
        expect(await albumSummaries(db), isEmpty);

        Future<void> expectAlbum(
          String title,
          String search,
          String key,
        ) async {
          final row = await trackRow(initial.id);
          expect(row['in_library'], 1);
          expect(row['album'], title);
          expect(row['album_search'], search);
          expect(row['album_title_key'], key);
          expect(row['album_artist_key'], 'ed sheeran');
          final owner = await db.select(db.trackAlbumArtists).getSingle();
          expect(owner.artistName, 'Ed Sheeran');
          final summary = (await albumSummaries(
            db,
            ownedBy: 'ed sheeran',
          )).single;
          expect(summary.title, title);
          expect(summary.trackCount, 1);
        }

        await writer.upsertCards(id, [
          track('a1', album: const CardRef(name: 'Café Live')),
        ]);
        await expectAlbum('Café Live', 'cafe live', 'café live');

        await writer.upsertCards(id, [sparse]);
        await expectAlbum('Café Live', 'cafe live', 'café live');

        await writer.upsertCards(id, [
          track('a1', album: const CardRef(name: 'Divide')),
        ]);
        await expectAlbum('Divide', 'divide', 'divide');
      },
    );

    test('caps and bad cards write nothing', () async {
      await installStreaming(rows);
      final before = await counts(db);
      await expectLater(
        writer.upsertCards(id, [for (var i = 0; i < 201; i++) track('t$i')]),
        throwsArgumentError,
      );
      await expectLater(writer.upsertCards(id, []), throwsArgumentError);
      await expectLater(
        writer.upsertCards(id, [track('a1', kind: OnlineCardKind.album)]),
        throwsArgumentError,
      );
      await expectLater(
        writer.upsertCards(id, [
          track('a1'),
          track('a2'),
          track('https://example.com/x'),
        ]),
        throwsArgumentError,
      );
      await expectLater(
        writer.upsertCards(id, [track('a1'), track('//host/x')]),
        throwsArgumentError,
      );
      await expectLater(
        writer.upsertCards(id, [track('a1'), track('x\ud800')]),
        throwsArgumentError,
      );
      final after = await counts(db);
      expect(after, before);
      expect(after.tracks, 0);
      expect(after.sources, 0);
    });

    test('200 cards are accepted', () async {
      await installStreaming(rows);
      final ids = await writer.upsertCards(id, [
        for (var i = 0; i < 200; i++) track('t$i'),
      ]);
      expect(ids, hasLength(200));
    });
  });

  group('cover url', () {
    test('a Subsonic-style link never reaches a row', () async {
      await installStreaming(
        rows,
        manifest: streamingWith(hosts: ['music.example.net']),
      );
      final ids = await writer.upsertCards(id, [
        track(
          'a1',
          artworkUrl: 'https://music.example.net/rest/getCoverArt.view?id=1&u=me&t=abc&s=salt',
        ),
      ]);
      expect((await trackRow(ids.single.value))['cover_url'], isNull);
      final dump = await db
          .customSelect(
            "SELECT COUNT(*) AS c FROM tracks WHERE cover_url LIKE '%salt%'",
          )
          .getSingle();
      expect(dump.read<int>('c'), 0);
    });

    test('a card with a bad percent escape does not stop the others', () async {
      await installStreaming(rows);
      final cards = [
        track('a1', artworkUrl: 'https://cdn.example.com/%FF.jpg'),
        track('b2', artworkUrl: 'https://cdn.example.com/x.jpg?q=%FF'),
        track('c3', artworkUrl: 'https://cdn.example.com/x.jpg?w=300'),
      ];
      final ids = await writer.upsertCards(id, cards);
      expect((await trackRow(ids[0].value))['cover_url'], isNull);
      expect((await trackRow(ids[1].value))['cover_url'], isNull);
      expect(
        (await trackRow(ids[2].value))['cover_url'],
        'https://cdn.example.com/x.jpg?w=300',
      );
      final saved = await writer.saveAsNewPlaylist(
        id,
        name: 'Mix',
        cards: cards,
      );
      expect(saved.trackCount, 3);
    });

    test('a home server picture is shown but never stored', () async {
      await installStreaming(
        rows,
        manifest: streamingWith(
          config: {
            'server': {'title': 'Server', 'mode': 'input', 'format': 'url'},
          },
        ),
      );
      await configOf(
        db,
        rows,
      ).setValue(id, 'server', 'https://nas.example.com');
      final ids = await writer.upsertCards(id, [
        track('a1', artworkUrl: 'http://192.168.1.5:8096/a.jpg'),
        track('b2', artworkUrl: 'https://nas.example.com/a.jpg'),
      ]);
      expect((await trackRow(ids[0].value))['cover_url'], isNull);
      expect((await trackRow(ids[1].value))['cover_url'], isNull);
    });

    test('a safe link is stored; one with a config value is not', () async {
      await installStreaming(
        rows,
        manifest: streamingWith(
          config: {
            'clientId': {'title': 'Client', 'mode': 'input', 'format': 'text'},
          },
        ),
      );
      await configOf(db, rows).setValue(id, 'clientId', 'secret123');
      final ids = await writer.upsertCards(id, [
        track('a1', artworkUrl: 'https://cdn.example.com/x.jpg?w=300'),
        track('b2', artworkUrl: 'https://cdn.example.com/x.jpg?cid=secret123'),
      ]);
      expect(
        (await trackRow(ids[0].value))['cover_url'],
        'https://cdn.example.com/x.jpg?w=300',
      );
      expect((await trackRow(ids[1].value))['cover_url'], isNull);
    });
  });

  test('a playlist of versions keeps a repeat, and undo releases only the '
      'songs it put into the library', () async {
    await installStreaming(rows);
    final ids = await writer.upsertCards(id, [track('a1'), track('a2')]);
    await writer.addToLibrary(id, [track('a1')]);
    Future<List<int>> inLibrary() async => [
      for (final r
          in await db
              .customSelect(
                'SELECT id FROM tracks WHERE in_library = 1 ORDER BY id',
              )
              .get())
        r.read<int>('id'),
    ];

    final saved = await writer.saveTracksAsNewPlaylist('Mix', [
      ids[0],
      ids[1],
      ids[1],
    ]);

    expect(saved.trackCount, 3);
    expect(saved.addedToLibrary, [ids[1]]);
    expect(await inLibrary(), [ids[0].value, ids[1].value]);
    final entries = await db
        .customSelect('SELECT track_id FROM playlist_entries ORDER BY sort_key')
        .get();
    expect(
      [for (final e in entries) e.read<int>('track_id')],
      [ids[0].value, ids[1].value, ids[1].value],
    );

    await writer.undoSaveAsNewPlaylist(saved.playlistUid, saved.addedToLibrary);
    expect(await inLibrary(), [ids[0].value]);
  });

  group('song link', () {
    test('a safe link is stored; a refused one clears a stored link', () async {
      await installStreaming(rows);
      final ok = await writer.upsertCards(id, [
        track('a1', webUrl: 'https://cdn.example.com/song/1'),
      ]);
      expect(
        (await trackRow(ok.single.value))['web_url'],
        'https://cdn.example.com/song/1',
      );
      await writer.upsertCards(id, [
        track('a1', webUrl: 'https://cdn.example.com/song/1?token=abc'),
      ]);
      expect((await trackRow(ok.single.value))['web_url'], isNull);
    });

    test('an address instead of a public name is refused', () async {
      await installStreaming(rows);
      final ids = await writer.upsertCards(id, [
        track('a1', webUrl: 'https://203.0.113.9/song/1'),
      ]);
      expect((await trackRow(ids.single.value))['web_url'], isNull);
    });

    test('a card without a link keeps the stored one', () async {
      await installStreaming(rows);
      final ids = await writer.upsertCards(id, [
        track('a1', webUrl: 'https://cdn.example.com/song/1'),
      ]);
      await writer.upsertCards(id, [track('a1', title: 'Renamed')]);
      expect(
        (await trackRow(ids.single.value))['web_url'],
        'https://cdn.example.com/song/1',
      );
    });

    test('a storage value in either link refuses it', () async {
      await installStreaming(rows);
      await putStorage(db, id, '{"session":"sess-9f3a77c1"}');
      final ids = await writer.upsertCards(id, [
        track(
          'a1',
          artworkUrl: 'https://cdn.example.com/x.jpg?k=sess-9f3a77c1',
          webUrl: 'https://cdn.example.com/s/sess-9f3a77c1/page',
        ),
        track('b2', webUrl: 'https://cdn.example.com/song/2'),
      ]);
      final first = await trackRow(ids[0].value);
      expect(first['cover_url'], isNull);
      expect(first['web_url'], isNull);
      expect(
        (await trackRow(ids[1].value))['web_url'],
        'https://cdn.example.com/song/2',
      );
    });

    test('saveAsNewPlaylist stores it', () async {
      await installStreaming(rows);
      await writer.saveAsNewPlaylist(
        id,
        name: 'Mix',
        cards: [track('a1', webUrl: 'https://cdn.example.com/song/1')],
      );
      final row = await db
          .customSelect("SELECT web_url FROM tracks WHERE locator = 'a1'")
          .getSingle();
      expect(row.read<String>('web_url'), 'https://cdn.example.com/song/1');
    });
  });

  group('plugin changed while the write starts', () {
    late _RacingConfig racing;
    setUp(() {
      racing = _RacingConfig(db, rows);
      writer = OnlineTrackWriter(
        db,
        rows,
        racing,
        storageOf(db),
        now: () => clock,
      );
    });

    test('removed: refused, nothing written', () async {
      await installStreaming(rows);
      racing.before = () async {
        await rows.remove(id);
      };
      await expectLater(
        writer.upsertCards(id, [track('a1')]),
        throwsA(isA<OnlineWriteRefused>()),
      );
      expect(await counts(db), (sources: 0, tracks: 0, playlists: 0));
    });

    test(
      'removed and installed again: refused, no source of the old one',
      () async {
        await installStreaming(rows);
        racing.before = () async {
          await rows.remove(id);
          clock = 2000;
          await installStreaming(rows);
        };
        await expectLater(
          writer.saveAsNewPlaylist(id, name: 'Mix', cards: [track('a1')]),
          throwsA(isA<OnlineWriteRefused>()),
        );
        expect(await counts(db), (sources: 0, tracks: 0, playlists: 0));
      },
    );
  });

  group('refused plugins', () {
    test('a view-only source: no write path leaves a row', () async {
      await installStreaming(
        rows,
        manifest: streamingWith(script: {'music.search': 'search.js'}),
      );
      for (final write in <Future<Object?> Function()>[
        () => writer.upsertCards(id, [track('a1')]),
        () => writer.favorite(id, track('a1')),
        () => writer.addToLibrary(id, [track('a1')]),
        () => writer.insertMissingCards(id, [track('a1')]),
      ]) {
        await expectLater(write(), throwsA(isA<OnlineWriteRefused>()));
      }
      expect(await counts(db), (sources: 0, tracks: 0, playlists: 0));
    });

    test('missing, removed and lyrics plugins', () async {
      await expectLater(
        writer.upsertCards(id, [track('a1')]),
        throwsA(isA<OnlineWriteRefused>()),
      );
      await installStreaming(rows);
      await rows.remove(id);
      await expectLater(
        writer.upsertCards(id, [track('a1')]),
        throwsA(isA<OnlineWriteRefused>()),
      );
      final lyrics = testInstallId(2);
      await rows.installOrRevive(
        lyrics,
        draftOf(packageOf()),
        const PluginSource.file('lyrics.zip'),
      );
      await expectLater(
        writer.saveAsNewPlaylist(lyrics, name: 'x', cards: [track('a1')]),
        throwsA(isA<OnlineWriteRefused>()),
      );
      expect((await counts(db)).sources, 0);
    });
  });

  group('saveAsNewPlaylist', () {
    Future<List<String>> entryLocators(String uid) async => [
      for (final r
          in await db
              .customSelect(
                'SELECT t.locator AS l FROM playlist_entries e '
                'JOIN tracks t ON t.id = e.track_id '
                'JOIN playlists p ON p.id = e.playlist_id '
                'WHERE p.uid = ? ORDER BY e.sort_key',
                variables: [Variable<String>(uid)],
              )
              .get())
        r.read<String>('l'),
    ];

    test('500 cards become one playlist in order', () async {
      await installStreaming(rows);
      final saved = await writer.saveAsNewPlaylist(
        id,
        name: 'Road trip',
        cards: [for (var i = 0; i < 500; i++) track('t$i')],
      );
      expect(saved.trackCount, 500);
      expect(await entryLocators(saved.playlistUid), [
        for (var i = 0; i < 500; i++) 't$i',
      ]);
    });

    test('a repeated id is saved once, the first wins', () async {
      await installStreaming(rows);
      final saved = await writer.saveAsNewPlaylist(
        id,
        name: 'Mix',
        cards: [
          track('a', title: 'First'),
          track('b'),
          track('a', title: 'Second'),
        ],
      );
      expect(saved.trackCount, 2);
      expect(await entryLocators(saved.playlistUid), ['a', 'b']);
      final r = await db
          .customSelect("SELECT title FROM tracks WHERE locator = 'a'")
          .getSingle();
      expect(r.read<String>('title'), 'First');
    });

    test('an empty name rolls back the playlist, tracks and source', () async {
      await installStreaming(rows);
      final before = await counts(db);
      await expectLater(
        writer.saveAsNewPlaylist(
          id,
          name: '  ',
          cards: [track('a'), track('b')],
        ),
        throwsArgumentError,
      );
      expect(await counts(db), before);
    });

    test(
      'a failure after the playlist row is inserted leaves nothing',
      () async {
        await installStreaming(rows);
        await db.customStatement(
          'CREATE TRIGGER refuse_entries BEFORE INSERT ON playlist_entries '
          "BEGIN SELECT RAISE(ABORT, 'refused'); END",
        );
        final before = await counts(db);
        await expectLater(
          writer.saveAsNewPlaylist(
            id,
            name: 'Mix',
            cards: [track('a'), track('b')],
          ),
          throwsA(anything),
        );
        expect(await counts(db), before);
        expect(before, (sources: 0, tracks: 0, playlists: 0));
      },
    );

    test('1001 cards and none are refused', () async {
      await installStreaming(rows);
      await expectLater(
        writer.saveAsNewPlaylist(
          id,
          name: 'x',
          cards: [for (var i = 0; i < 1001; i++) track('t$i')],
        ),
        throwsArgumentError,
      );
      await expectLater(
        writer.saveAsNewPlaylist(id, name: 'x', cards: []),
        throwsArgumentError,
      );
    });

    test('the playlist is seen only after the commit, once', () async {
      await installStreaming(rows);
      final seen = <List<String>>[];
      final sub = db
          .select(db.playlists)
          .watch()
          .listen((l) => seen.add([for (final p in l) p.name]));
      await until(() => seen.isNotEmpty, what: 'first emission of the watch');
      final base = seen.length;
      await writer.saveAsNewPlaylist(
        id,
        name: 'Fresh',
        cards: [for (var i = 0; i < 50; i++) track('t$i')],
      );
      // reuse-ok: test-real-sleep: negative-wait: a second emission (a partial list before the commit) would need time to arrive; nothing positive to wait for
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await sub.cancel();
      expect(seen.length - base, 1);
      expect(seen.last, contains('Fresh'));
    });
  });

  test('removing a near-budget song leaves extra_tags byte size unchanged so a card upsert and Undo keep all 10 artist refs', () async {
    await installStreaming(rows);
    List<CardRef> tenArtists(String prefix) => [
      for (var i = 0; i < 10; i++)
        CardRef(id: '$prefix$i${'x' * 184}', name: 'A$i${'n' * 198}'),
    ];

    OnlineCard cardWith(String prefix) => track(
      'near-budget',
      title: 'Full Credits',
      artist: [for (var i = 0; i < 10; i++) 'A$i${'n' * 198}'].join(', '),
      artists: tenArtists(prefix),
    );

    clock = 1000;
    final added = await writer.addToLibrary(id, [cardWith('a')]);
    expect(added, (added: 1, already: 0, notRemote: 0));
    final trackId = TrackId((await db.select(db.tracks).getSingle()).id);

    Future<String?> readExtraTags() async {
      final detail = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(trackId.value))).getSingleOrNull();
      return detail?.extraTags;
    }

    final beforeRemove = await readExtraTags();
    expect(beforeRemove, isNotNull);
    final beforeBytes = utf8.encode(beforeRemove!).length;
    expect(beforeBytes, 4090);
    expect(beforeBytes, lessThanOrEqualTo(maxExtraTagsBytes));
    expect(decodeCardRefs(beforeRemove).artists, hasLength(10));

    final membership = MembershipRepository(db);
    final receipt = await membership.removeRemote([trackId], 2000);
    final afterRemove = await readExtraTags();
    expect(afterRemove, beforeRemove);
    expect(utf8.encode(afterRemove!).length, beforeBytes);

    clock = 3000;
    await writer.upsertCards(id, [cardWith('b')]);
    expect((await trackRow(trackId.value))['updated_at'], 3000);
    final afterUpsert = await readExtraTags();
    expect(afterUpsert, isNotNull);
    expect(utf8.encode(afterUpsert!).length, beforeBytes);
    final upsertedRefs = decodeCardRefs(afterUpsert).artists;
    expect(upsertedRefs, hasLength(10));
    expect(upsertedRefs.every((a) => a.id.startsWith('b')), isTrue);

    await membership.undoRemoteRemoval(receipt, 4000);
    final restoredRow = await trackRow(trackId.value);
    expect(restoredRow['in_library'], 1);
    expect(restoredRow['added_at'], 1000);
    final afterUndo = await readExtraTags();
    expect(afterUndo, afterUpsert);
    expect(decodeCardRefs(afterUndo).artists, hasLength(10));
  });
}
