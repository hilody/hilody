import 'package:drift/drift.dart' show TableUpdate, Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart' hide TrackEdits;
import 'package:hilody/src/database/track_names_write.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/info/song_details_query.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/card_refs.dart';
import 'package:hilody/src/online/ui/menus/online_song_entry_impl.dart';
import 'package:hilody/src/plugins/data/run/plugin_runner.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';

import '../../../database/support/test_db.dart';
import '../../../plugins/data/store_test_support.dart';
import '../../../plugins/state/remote_sources_support.dart';
import '../../../support/async_settle.dart';
import '../../tracks/tracks_test_support.dart'
    show configOf, repoSource, streamingWith;
import '../../../support/test_cloud_connections.dart';

const _web = 'https://music.audius.co/the-weeknd/blinding-lights';
const _pages = {
  'search': 'search.js',
  'stream': 'stream.js',
  'artist': 'artist.js',
  'album': 'album.js',
};
const _noPages = {'search': 'search.js', 'stream': 'stream.js'};
const _refs = CardRefs(
  artists: [
    RefEntry(id: 'a1', name: 'The Weeknd'),
    RefEntry(id: 'a2', name: 'Daft Punk'),
  ],
  album: RefEntry(id: 'al1', name: 'Starboy'),
);

/// Fails the test when a plugin script is run.
class _NoRunner extends Fake implements PluginRunner {
  var called = false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    called = true;
    throw TestFailure('a plugin script was run');
  }
}

final _a = testInstallId(1);
final _b = testInstallId(4);

void main() {
  late SourceWorld w;
  late _NoRunner runner;
  late List<OnlineSongLinks> seen;
  late ProviderSubscription<OnlineSongLinks> sub;

  setUp(() {
    runner = _NoRunner();
    w = SourceWorld(
      more: [
        onlineSongEntryProvider.overrideWithValue(const OnlineSongEntryImpl()),
        pluginRunnerProvider.overrideWithValue(runner),
      ],
    );
    seen = [];
    sub = w.container.listen(
      Provider((_) => const OnlineSongLinks()),
      (_, _) {},
    );
  });

  tearDown(() async {
    sub.close();
    await w.dispose();
    expect(runner.called, isFalse, reason: 'no plugin run');
    expect(w.fetcher.calls, isEmpty, reason: 'no network request');
  });

  Future<PluginRow> install(
    String id, {
    PluginSource source = repoSource,
    Map<String, String> script = _pages,
    List<String> hosts = const ['*.audius.co', 'cdn.example.com'],
    Map<String, Object?> config = const {},
  }) async {
    await w.container.read(pluginServicesProvider).queue.startup;
    final json = streamingWith(script: script, hosts: hosts, config: config);
    final package = packageOf(json, {
      for (final f in script.values) 'src/$f': 'function execute(i) {}',
    });
    final folder = await w.container
        .read(pluginFilesProvider)
        .write(id, package);
    final (_, row) = await w.container
        .read(pluginRowsProvider)
        .installOrRevive(id, draftOf(package, folder), source);
    return row;
  }

  /// A stored online song of [row]: the source row the writer makes, the
  /// track with its texts and link, and its stored ids.
  Future<TrackId> addSong(
    PluginRow row, {
    String? artist = 'The Weeknd & Daft Punk',
    String? album = 'Starboy',
    String? webUrl = _web,
    String? extra,
  }) async {
    final db = w.db;
    final source = await addSource(
      db,
      kind: SourceKind.plugin,
      root: row.installId,
      name: row.name,
    );
    await db.customStatement('UPDATE sources SET account = ? WHERE id = ?', [
      pluginSourceAccount(row),
      source,
    ]);
    final id = await addTrack(
      db,
      source,
      locator: 'song-1',
      status: TrackStatus.remote,
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      TracksCompanion(
        artist: Value(artist),
        album: Value(album),
        webUrl: Value(webUrl),
      ),
    );
    if (extra != null) {
      await db
          .into(db.trackDetails)
          .insert(
            TrackDetailsCompanion(trackId: Value(id), extraTags: Value(extra)),
          );
    }
    return TrackId(id);
  }

  /// Writes the storage map as the runner does, through drift, so streams
  /// are told.
  Future<void> putStorage(AppDatabase db, String id, String json) =>
      (db.update(db.pluginData)..where((t) => t.installId.equals(id))).write(
        PluginDataCompanion(storageJson: Value(json)),
      );

  String refs([CardRefs r = _refs]) => encodeCardRefs(null, r)!;

  /// Starts watching the facts of [id], as a page would.
  Future<void> watch(TrackId id) async {
    final d = (await watchSongDetails(w.db, id, traitsOf: testTraitsOf).first)!;
    final key = OnlineSongKey(
      id: id,
      remote: d.remote!,
      artistText: d.artistText,
      albumName: d.album,
    );
    sub = w.container.listen(
      onlineSongLinksProvider(key),
      (_, next) => seen.add(next),
    );
  }

  OnlineSongLinks now() => sub.read();

  Future<void> waitFor(bool Function(OnlineSongLinks l) test, String what) =>
      until(() => test(now()), what: what);

  List<String?> places(OnlineSongLinks l) => [
    for (final p in l.artists) p.place?.location,
  ];

  bool full(OnlineSongLinks l) =>
      places(l).first != null && l.album!.place != null && l.webLink != null;

  test('an available source gives artists, album and the link', () async {
    final id = await addSong(await install(_a), extra: refs());
    await watch(id);
    await waitFor(full, 'the pages and the link');
    final l = now();
    expect(
      [for (final p in l.artists) p.text].join(),
      'The Weeknd & Daft Punk',
    );
    expect(l.artists.first.place!.name, 'The Weeknd');
    expect(l.artists.first.place!.location, contains('/artist/a1'));
    expect(l.album!.place!.location, contains('/album/al1'));
    expect(l.album!.place!.name, 'Starboy');
    expect(l.webLink, _web);
  });

  test('a saved artist edit keeps the link, watched and read once', () async {
    final id = await addSong(await install(_a), extra: refs());
    await watch(id);
    await waitFor(full, 'the pages');

    final db = w.db;
    final track = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(id.value))).getSingle();
    await writeTrackNames(
      db,
      id.value,
      const TrackNames({
        TrackNameTable.artists: [
          (key: 'abel', name: 'Abel'),
          (key: 'daft punk', name: 'Daft Punk'),
        ],
      }),
      fresh: false,
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id.value))).write(
      const TracksCompanion(artist: Value('Abel & Daft Punk')),
    );
    await upsertTrackEdit(
      db,
      trackUid: track.uid,
      edits: TrackEdits({TrackEditField.artist: 'Abel & Daft Punk'}),
      source: TrackSource(artists: ['The Weeknd', 'Daft Punk']),
      sourceKind: TrackEditSourceKind.plugin,
      now: 1,
    );
    // Menus and Now playing pass the stored artist text of the row.
    Future<OnlineSongKey> rowKey() async {
      final d = (await watchSongDetails(db, id, traitsOf: testTraitsOf).first)!;
      final t = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(id.value))).getSingle();
      return OnlineSongKey(
        id: id,
        remote: d.remote!,
        artistText: t.artist,
        albumName: t.album,
      );
    }

    sub.close();
    final key = await rowKey();
    sub = w.container.listen(onlineSongLinksProvider(key), (_, _) {});
    bool linked(OnlineSongLinks l) =>
        places(l).length == 3 &&
        places(l).first?.contains('/artist/a1') == true;
    await waitFor(linked, 'the edited names to link');
    expect(places(now())[2], contains('/artist/a2'));

    // The same page sees a later change of the names, under the same key.
    await writeTrackNames(
      db,
      id.value,
      const TrackNames({
        TrackNameTable.artists: [(key: 'daft punk', name: 'Daft Punk')],
      }),
      fresh: false,
    );
    db.notifyUpdates({const TableUpdate('track_artists')});
    await waitFor((l) => !linked(l), 'the watched names to change');

    final once = await const OnlineSongEntryImpl().readLinks(w.container, key);
    expect(once, now());
  });

  test('before the source state is known nothing is linked', () async {
    final id = await addSong(await install(_a), extra: refs());
    await watch(id);
    // The first answer comes before the plugin rows have arrived.
    expect(
      seen.isEmpty ? now() : seen.first,
      OnlineSongLinks.plain(
        OnlineSongKey(
          id: id,
          remote: (await watchSongDetails(
            w.db,
            id,
            traitsOf: testTraitsOf,
          ).first)!.remote!,
          artistText: 'The Weeknd & Daft Punk',
          albumName: 'Starboy',
        ),
      ),
    );
    await waitFor(full, 'the state to arrive');
  });

  test(
    'removed: plain names, the link works; reinstall brings the pages back',
    () async {
      final id = await addSong(await install(_a), extra: refs());
      await watch(id);
      await waitFor(full, 'the pages');

      await w.remove(_a);
      await waitFor((l) => places(l).every((p) => p == null), 'the removal');
      expect(now().album, const OnlineAlbum('Starboy'));
      expect(now().webLink, _web, reason: 'the stored link still works');

      await install(_a);
      await waitFor(full, 'the reinstall');
    },
  );

  test(
    'a file reinstall with other hosts keeps the old link working',
    () async {
      final id = await addSong(
        await install(_a, source: fileSource),
        extra: refs(),
      );
      await watch(id);
      await waitFor(full, 'the pages');

      await w.remove(_a);
      await waitFor((l) => l.album!.place == null, 'the removal');
      // The same id, another install: its hosts never judge the old song.
      await install(
        _a,
        source: const PluginSource.file('other.zip'),
        hosts: const ['other.example.org'],
      );
      await pumpEventQueue(times: 50);
      await waitFor(
        (l) => l.webLink == _web && l.album!.place == null,
        'the new install',
      );
      expect(places(now()).every((p) => p == null), isTrue);
    },
  );

  test('locked: no pages, the link still passes the live rule', () async {
    // Older sources first, so the tested one is past any Free limit (one or
    // two sources): the premise is the app's own answer, not a count here.
    for (var n = 1; n <= 3; n++) {
      await install(
        testInstallId(n),
        source: PluginSource.file('older-$n.zip'),
      );
    }
    final row = await install(_b, source: secondRepoSource);
    final id = await addSong(row, extra: refs());
    final sources = w.container.listen(remoteSourcesProvider, (_, _) {});
    addTearDown(sources.close);
    await until(
      () => sources.read().stateOf(w.songOf(row)) == TrackSourceState.locked,
      what: 'the source to count as locked',
    );
    await watch(id);
    await waitFor((l) => l.webLink != null, 'the state');
    expect(places(now()).every((p) => p == null), isTrue);
    expect(now().album!.place, isNull);

    w.license.set(LicenseStatus.granted);
    await waitFor(full, 'Pro to unlock it');
    w.license.set(LicenseStatus.locked);
    await waitFor((l) => l.album!.place == null, 'the lock to come back');
    expect(now().webLink, _web);
  });

  test('a plugin without the pages shows names and the link', () async {
    final id = await addSong(
      await install(_a, script: _noPages),
      extra: refs(),
    );
    await watch(id);
    await waitFor((l) => l.webLink != null, 'the state');
    expect(places(now()).every((p) => p == null), isTrue);
    expect(now().album, const OnlineAlbum('Starboy'));
  });

  test('an update that adds or drops a page is followed', () async {
    final row = await install(_a, script: _noPages);
    final id = await addSong(row, extra: refs());
    await watch(id);
    await waitFor((l) => l.webLink != null, 'the state');
    expect(now().album!.place, isNull);

    final json = streamingWith(script: _pages);
    final package = packageOf(json, {
      for (final f in _pages.values) 'src/$f': 'function execute(i) {}',
    });
    await w.container
        .read(pluginRowsProvider)
        .switchPackage(_a, draftOf(package));
    await waitFor(full, 'the new pages');
  });

  test(
    'an old row without ids and a bad stored text give plain names',
    () async {
      final row = await install(_a);
      final old = await addSong(row);
      await watch(old);
      await waitFor((l) => l.webLink != null, 'the state');
      expect(places(now()).every((p) => p == null), isTrue);
      expect(now().album, const OnlineAlbum('Starboy'));
      sub.close();

      for (final bad in [
        '{not json',
        '[]',
        '{"v":2,"online":{}}',
        '{"v":1,"online":7}',
      ]) {
        final id = await addSong(row, extra: bad);
        seen.clear();
        await watch(id);
        await waitFor((l) => l.webLink != null, 'the state for $bad');
        expect(places(now()).every((p) => p == null), isTrue, reason: bad);
        expect(now().album!.place, isNull, reason: bad);
        sub.close();
      }
    },
  );

  test('the ids changing in the database change the pages', () async {
    final id = await addSong(await install(_a), extra: refs());
    await watch(id);
    await waitFor(full, 'the pages');

    final other = CardRefs(
      artists: [const RefEntry(id: 'b9', name: 'The Weeknd')],
      album: const RefEntry(id: 'al9', name: 'Starboy'),
    );
    await (w.db.update(w.db.trackDetails)
          ..where((t) => t.trackId.equals(id.value)))
        .write(TrackDetailsCompanion(extraTags: Value(refs(other))));
    await waitFor(
      (l) => l.album!.place!.location.contains('al9'),
      'the new ids',
    );
    expect(places(now())[0], contains('/artist/b9'));
    expect(places(now()).where((p) => p != null), hasLength(1));

    await (w.db.update(w.db.trackDetails)
          ..where((t) => t.trackId.equals(id.value)))
        .write(const TrackDetailsCompanion(extraTags: Value(null)));
    await waitFor((l) => l.album!.place == null, 'the ids to go');
  });

  test(
    'a setting or stored value inside the link hides it while live',
    () async {
      final row = await install(
        _a,
        config: {
          'key': {'title': 'Key', 'mode': 'input', 'format': 'text'},
        },
      );
      final id = await addSong(
        row,
        webUrl: 'https://music.audius.co/s?ref=abc',
      );
      await watch(id);
      await waitFor((l) => l.webLink != null, 'the link');

      final config = configOf(w.db, w.container.read(pluginRowsProvider));
      await config.setValue(_a, 'key', 'abc');
      await waitFor((l) => l.webLink == null, 'the setting to hide it');
      await config.setValue(_a, 'key', 'zzz');
      await waitFor((l) => l.webLink != null, 'the link to come back');

      await putStorage(w.db, _a, '{"session":"abc"}');
      await waitFor((l) => l.webLink == null, 'the storage value to hide it');
      await putStorage(w.db, _a, '{}');
      await waitFor((l) => l.webLink != null, 'the link to come back again');
    },
  );

  test('a refused link is none; a failed read never throws', () async {
    for (final url in [
      'http://music.audius.co/x',
      'https://music.audius.co:8443/x',
      'https://music.audius.co/x#t',
      'https://music.audius.co/x?token=1',
      'https://elsewhere.example.org/x',
      null,
    ]) {
      final id = await addSong(await install(_a), webUrl: url, extra: refs());
      seen.clear();
      await watch(id);
      await waitFor((l) => l.album!.place != null, 'the pages for $url');
      expect(now().webLink, isNull, reason: '$url');
      sub.close();
    }
  });

  test('an update of the hosts changes the live link', () async {
    final row = await install(_a, hosts: const ['cdn.example.com']);
    final id = await addSong(row);
    await watch(id);
    await pumpEventQueue(times: 50);
    await waitFor((l) => l.album != null && l.webLink == null, 'the state');

    final json = streamingWith(script: _pages);
    final package = packageOf(json, {
      for (final f in _pages.values) 'src/$f': 'function execute(i) {}',
    });
    await w.container
        .read(pluginRowsProvider)
        .switchPackage(_a, draftOf(package));
    await waitFor((l) => l.webLink == _web, 'the new hosts');
  });

  group('a one-time read gives what the watched facts give', () {
    Future<OnlineSongLinks> readOnce(TrackId id) async {
      final d = (await watchSongDetails(
        w.db,
        id,
        traitsOf: testTraitsOf,
      ).first)!;
      return const OnlineSongEntryImpl().readLinks(
        w.container,
        OnlineSongKey(
          id: id,
          remote: d.remote!,
          artistText: d.artistText,
          albumName: d.album,
        ),
      );
    }

    test('an available source: pages and link', () async {
      final id = await addSong(await install(_a), extra: refs());
      await watch(id);
      await waitFor(full, 'the pages and the link');
      expect(await readOnce(id), now());
    });

    test('a removed plugin: plain names, the stored link', () async {
      final id = await addSong(await install(_a), extra: refs());
      await watch(id);
      await waitFor(full, 'the pages');
      await w.remove(_a);
      await waitFor((l) => l.album!.place == null, 'the removal');
      final once = await readOnce(id);
      expect(once, now());
      expect(once.webLink, _web);
    });

    test('a plugin without artist and album pages links no name', () async {
      final id = await addSong(
        await install(_a, script: _noPages),
        extra: refs(),
      );
      await watch(id);
      await waitFor((l) => l.webLink != null, 'the state');
      final once = await readOnce(id);
      expect(once, now());
      expect(once.album!.place, isNull);
      expect(once.artists.every((p) => p.place == null), isTrue);
    });

    test('cold: nothing watched before, the pages are still there', () async {
      final id = await addSong(await install(_a), extra: refs());
      // As the app has it: the source state runs from the player's start, the
      // plugin list has never been read by a page.
      w.container.read(remoteSourcesProvider);
      await w.container.read(streamingPluginRowsProvider.future);
      final once = await readOnce(id);
      expect(once.artists.first.place, isNotNull);
      expect(once.album!.place, isNotNull);
      expect(once.webLink, _web);
    });
  });
}
