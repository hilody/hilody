import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/domain/browse/browse_items.dart';
import 'package:kanaru/src/library/domain/browse/folder_tree.dart';
import 'package:kanaru/src/library/domain/browse/list_sections.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/natural_compare.dart';
import 'package:kanaru/src/library/domain/browse/section_keys.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/domain/music_folder.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_sort.dart';
import 'package:kanaru/src/library/state/browse/collection_providers.dart';
import 'package:kanaru/src/library/state/browse/section_providers.dart';
import 'package:kanaru/src/library/state/browse/song_list_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/platform/domain/storage_volumes.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import 'support/library_fixture.dart';

const _tick = Duration(milliseconds: 15);

/// Names that stress the `#` group: digits, symbols, other scripts, accents.
const _names = [
  'Abe',
  'abel',
  'Đen Vâu',
  'Zoe',
  '1999',
  '(Hold) Me',
  '米津玄師',
  'Ơi',
];

/// The keys of [sections] in order, and that no key repeats.
List<SectionKey> distinctKeys(ListSections s) {
  final keys = [for (final r in s.runs) r.key];
  expect(keys.toSet(), hasLength(keys.length), reason: 'a key repeats: $keys');
  return keys;
}

/// Expands runs to one key per row.
List<SectionKey> perRow(ListSections s) => [
  for (final r in s.runs)
    for (var i = 0; i < r.count; i++) r.key,
];

void main() {
  late AppDatabase db;
  late ProviderContainer c;
  late int src;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    src = await addSource(db);
    var n = 0;
    for (final name in _names) {
      await addLibraryTrack(
        db,
        source: src,
        locator: 't${n++}.flac',
        title: name,
        artists: [name],
        album: name,
        genre: name,
        year: 2000 + n % 3,
        addedAt: DateTime(2025, 1 + n).millisecondsSinceEpoch,
      );
    }
    c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        browseRefreshIntervalProvider.overrideWithValue(_tick),
      ],
    );
    addTearDown(c.dispose);
  });

  CollectionViewKey by(SortCriterion s, {bool desc = false}) =>
      (sort: SortOrder.by(s, descending: desc), filter: '');

  /// Waits for a collection list, then returns its sections and names.
  Future<(ListSections, List<String>)> read<T>(
    ProviderListenable<ListSections> sections,
    ProviderListenable<AsyncValue<List<T>>> list,
    String Function(T) name,
  ) async {
    c.listen(list, (_, _) {});
    await until(() => c.read(list).hasValue);
    await until(() => c.read(sections).total > 0);
    return (
      c.read(sections),
      [for (final i in c.read(list).requireValue) name(i)],
    );
  }

  group('name lists', () {
    for (final desc in [false, true]) {
      test('albums by name ${desc ? 'Z to A' : 'A to Z'}', () async {
        final k = by(SortCriterion.title, desc: desc);
        final (s, names) = await read<AlbumSummary>(
          albumSectionsProvider(k),
          albumListProvider(k),
          (a) => a.title,
        );
        expect(s.total, names.length);
        final keys = distinctKeys(s);
        expect(
          keys[desc ? keys.length - 1 : 0],
          SectionKey.other,
          reason: '# is first A to Z, last Z to A',
        );
        // Each row's key is that of the name the sort compared by.
        expect(perRow(s), [
          for (final n in names) letterSectionOf(sortKeyOf(n)),
        ]);
        expect(keys, contains(SectionKey.letter('D')), reason: 'Đ folds to D');
        expect(keys, contains(SectionKey.letter('O')), reason: 'Ơ folds to O');
      });

      test('artists by name ${desc ? 'Z to A' : 'A to Z'}', () async {
        final k = by(SortCriterion.title, desc: desc);
        final (s, names) = await read<ArtistSummary>(
          artistSectionsProvider(k),
          artistListProvider(k),
          (a) => a.name,
        );
        distinctKeys(s);
        expect(perRow(s), [
          for (final n in names) letterSectionOf(sortKeyOf(n)),
        ]);
      });

      test('genres by name ${desc ? 'Z to A' : 'A to Z'}', () async {
        final k = by(SortCriterion.title, desc: desc);
        final (s, names) = await read<GenreSummary>(
          genreSectionsProvider(k),
          genreListProvider(k),
          (g) => g.name,
        );
        distinctKeys(s);
        expect(perRow(s), [
          for (final n in names) letterSectionOf(sortKeyOf(n)),
        ]);
      });
    }

    test('albums by year, by date added, by track count', () async {
      final year = by(SortCriterion.year);
      final (ys, _) = await read<AlbumSummary>(
        albumSectionsProvider(year),
        albumListProvider(year),
        (a) => a.title,
      );
      expect(ys.total, _names.length);
      expect(
        [for (final r in ys.runs) r.key].every((k) => k is YearSection),
        isTrue,
      );
      final added = by(SortCriterion.dateAdded);
      final (ds, _) = await read<AlbumSummary>(
        albumSectionsProvider(added),
        albumListProvider(added),
        (a) => a.title,
      );
      expect(
        [for (final r in ds.runs) r.key].every((k) => k is MonthSection),
        isTrue,
      );
      final count = by(SortCriterion.trackCount);
      final (cs, _) = await read<AlbumSummary>(
        albumSectionsProvider(count),
        albumListProvider(count),
        (a) => a.title,
      );
      expect(cs.runs.single.key, SectionKey.count(CountBand.songs1));
    });

    test('artists by track count and album count', () async {
      for (final (criterion, band) in [
        (SortCriterion.trackCount, CountBand.songs1),
        (SortCriterion.albumCount, CountBand.albums1),
      ]) {
        final k = by(criterion);
        final (s, _) = await read<ArtistSummary>(
          artistSectionsProvider(k),
          artistListProvider(k),
          (a) => a.name,
        );
        expect(s.runs.single.key, SectionKey.count(band), reason: '$criterion');
      }
    });

    test('an order without groups gives none', () async {
      final k = by(SortCriterion.dateModified);
      c.listen(albumListProvider(k), (_, _) {});
      expect(c.read(albumSectionsProvider(k)), ListSections.none);
    });

    test('nothing loaded yet gives none', () {
      final k = by(SortCriterion.title);
      expect(c.read(genreSectionsProvider(k)), ListSections.none);
    });
  });

  group('folders', () {
    MusicFolder root() => MusicFolder(
      sourceId: 1,
      sourceUid: 'uid1',
      root: '/music/Music',
      volume: const StorageVolume(root: '/', kind: StorageVolumeKind.home),
      name: 'Music',
    );

    test('flat rows: leading space, symbol, digit and accent', () {
      final names = [' lead', '(x)', '2024', 'Đĩa', 'alpha', 'Beta'];
      final roots = buildFolderTrees(
        [root()],
        [
          for (final n in names)
            (sourceId: 1, locator: '$n/a.flac', coverKey: null),
        ],
      );
      final sorted = flatFolders(roots)
        ..sort((a, b) => naturalCompare(a.name, b.name));
      final s = sectionsOfFlatFolders(
        sorted,
        SortOrder.by(SortCriterion.title),
      );
      expect(perRow(s), [
        for (final f in sorted) letterSectionOf(naturalKeyOf(f.name).folded),
      ]);
      expect(distinctKeys(s).first, SectionKey.other);
      expect(s.runs.first.count, 3, reason: ' lead, (x) and 2024');
    });

    test('flat rows by song count', () {
      final roots = buildFolderTrees(
        [root()],
        [
          for (var i = 0; i < 12; i++)
            (sourceId: 1, locator: 'big/$i.flac', coverKey: null),
          (sourceId: 1, locator: 'one/a.flac', coverKey: null),
        ],
      );
      final rows = flatFolders(roots)
        ..sort((a, b) => b.songCount - a.songCount);
      final s = sectionsOfFlatFolders(
        rows,
        SortOrder.by(SortCriterion.trackCount, descending: true),
      );
      expect(s.runs.map((r) => r.key), [
        SectionKey.count(CountBand.songs10),
        SectionKey.count(CountBand.songs1),
      ]);
    });

    test('subfolders of one folder by name', () {
      final tree = buildFolderTrees(
        [root()],
        [
          for (final n in ['b', 'a', '9', 'Ê'])
            (sourceId: 1, locator: '$n/x.flac', coverKey: null),
        ],
      ).single.node;
      final s = sectionsOfSubfolders(tree.children);
      expect(perRow(s), [
        for (final f in tree.children)
          letterSectionOf(naturalKeyOf(f.name).folded),
      ]);
      expect(distinctKeys(s), [
        SectionKey.other,
        SectionKey.letter('A'),
        SectionKey.letter('B'),
        SectionKey.letter('E'),
      ]);
    });
  });

  group('playlist entries', () {
    PlaylistEntryView e(
      int id,
      String title, {
      String? artist,
      int? duration,
      int plays = 0,
    }) => PlaylistEntryView(
      id: 0,
      uid: 'e$id',
      info: TrackInfo(
        id: TrackId(id),
        title: title,
        artist: artist,
        durationMs: duration,
        playCount: plays,
        status: TrackAvailability.present,
        relPath: 'p$id',
      ),
    );

    final entries = [
      e(1, 'Beta', artist: 'Zed', duration: 200000, plays: 0),
      e(2, ' spaced', artist: '(x)', duration: 100000, plays: 12),
      e(3, 'alpha', artist: null, duration: null, plays: 120),
      e(4, '2024', artist: 'Abe', duration: 400000, plays: 3),
      e(5, 'Đào', artist: 'Đen', duration: 280000, plays: 55),
    ];

    for (final desc in [false, true]) {
      test('title ${desc ? 'desc' : 'asc'} follows the sorted entries', () {
        final sort = SortOrder.by(SortCriterion.title, descending: desc);
        final shown = sortPlaylistEntries(entries, sort);
        final s = sectionsOfPlaylistEntries(shown, sort);
        expect(perRow(s), [
          for (final x in shown)
            letterSectionOf(NaturalKey(x.info.title).folded),
        ]);
        expect(distinctKeys(s)[desc ? s.runs.length - 1 : 0], SectionKey.other);
      });
    }

    test('artist: a missing artist is the ? run at the end', () {
      final sort = SortOrder.by(SortCriterion.artist);
      final shown = sortPlaylistEntries(entries, sort);
      final s = sectionsOfPlaylistEntries(shown, sort);
      expect(s.runs.last.key, SectionKey.missing);
      expect(shown.last.uid, 'e3');
      expect(distinctKeys(s).first, SectionKey.other);
    });

    test('duration and play count bands', () {
      final byDuration = SortOrder.by(SortCriterion.duration);
      final d = sectionsOfPlaylistEntries(
        sortPlaylistEntries(entries, byDuration),
        byDuration,
      );
      expect(d.runs.map((r) => r.key), [
        SectionKey.duration(DurationBand.under3),
        SectionKey.duration(DurationBand.from3),
        SectionKey.duration(DurationBand.from4),
        SectionKey.duration(DurationBand.from5),
        SectionKey.missing,
      ]);
      final byPlays = SortOrder.by(SortCriterion.playCount, descending: true);
      final p = sectionsOfPlaylistEntries(
        sortPlaylistEntries(entries, byPlays),
        byPlays,
      );
      expect(p.runs.map((r) => r.key), [
        SectionKey.plays(PlayBand.from100),
        SectionKey.plays(PlayBand.from50),
        SectionKey.plays(PlayBand.from10),
        SectionKey.plays(PlayBand.from1),
        SectionKey.plays(PlayBand.none),
      ]);
    });

    test('playlist order has no groups', () {
      final sort = SortOrder.by(SortCriterion.playlistOrder);
      expect(sectionsOfPlaylistEntries(entries, sort), ListSections.none);
    });

    test('an empty page has no runs', () {
      expect(
        sectionsOfPlaylistEntries(const [], SortOrder.by(SortCriterion.title)),
        ListSections.none,
      );
    });
  });
}
