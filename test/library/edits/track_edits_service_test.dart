import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        OrderingTerm,
        QueryExecutor,
        QueryInterceptor,
        Value,
        Variable;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/edits/edited_albums.dart';
import 'package:hilody/src/library/data/edits/tag_editor_loader.dart';
import 'package:hilody/src/library/domain/song_lookup/song_candidate.dart';
import 'package:hilody/src/library/domain/song_lookup/song_fill.dart';
import 'package:hilody/src/library/domain/song_lookup/song_match.dart';
import 'package:hilody/src/library/domain/tags/tag_editor.dart';
import 'package:hilody/src/library/data/edits/track_edits_service.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/edits/track_rebuilder.dart';
import 'package:hilody/src/library/data/scan/library_passes.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/scan_diff.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/scan_folder.dart';
import 'package:hilody/src/library/domain/scan/scan_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/library/domain/tags/track_edit_op.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/state/edit/track_edits_providers.dart';
import 'package:hilody/src/library/state/scan/album_grouping_settings.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../database/support/test_db.dart';
import '../../support/test_cloud_connections.dart';
import '../scan/support/scan_fixtures.dart';

typedef F = TrackEditField;

class _ArtistUseReads extends QueryInterceptor {
  int count = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (statement.startsWith('SELECT 1 FROM track_artists')) count++;
    return executor.runSelect(statement, args);
  }
}

/// Runs [run] once, between the pass's reads and its writes.
class _AfterArtistRead extends QueryInterceptor {
  Future<Object?> Function()? run;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await executor.runSelect(statement, args);
    if (statement.startsWith('SELECT track_id, artist_key')) {
      final once = run;
      run = null;
      await once?.call();
    }
    return rows;
  }
}

void main() {
  late AppDatabase db;
  late ScanFolder folder;
  var grouping = AlbumGrouping.defaults;

  setUp(() async {
    grouping = AlbumGrouping.defaults;
    db = openTestDb();
    folder = await addScanFolder(db);
  });
  tearDown(() => db.close());

  Future<void> passes([Set<String>? titles]) async {
    await runLibraryPasses(db, grouping: grouping, baseTitleKeys: titles);
  }

  TrackEditsService service({
    Future<void> Function(Set<String>)? run,
    CloudSourceTraits? Function(String kind) traitsOf = testTraitsOf,
  }) {
    const tags = TagTrackRebuilder(_rules);
    return TrackEditsService(
      db: db,
      rebuilderOf: (_) => tags,
      grouping: () => grouping,
      runLibraryPasses: run ?? passes,
      traitsOf: traitsOf,
      now: () => 9000,
    );
  }

  Future<int> add(
    String path,
    TagFields? fields, {
    int? tagsVersion,
    int? sourceId,
  }) async {
    final out = await writeBatch(db, sourceId ?? folder.sourceId, [
      PendingSnapshotWrite(
        PendingTrackSnapshot(
          sourceId: sourceId ?? folder.sourceId,
          sourceUid: folder.sourceUid,
          locator: path,
          relPath: path,
          mtimeMs: 10,
          sizeBytes: 100,
          revision: '10:100',
          read: TagRead(path: path, fields: fields),
          now: 1000,
          tagsVersion: tagsVersion ?? (fields == null ? 0 : tagsPassVersion),
        ),
      ),
    ]);
    return out.snapshotIds.single;
  }

  Future<int> addServer({String kind = SourceKind.subsonic}) async {
    final server = await db
        .into(db.sources)
        .insert(
          SourcesCompanion.insert(
            uid: 'src:sub/1',
            kind: kind,
            name: 'Server',
            addedAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.sourceMounts)
        .insert(
          SourceMountsCompanion.insert(
            sourceId: Value(server),
            root: const Value('https://server.example/'),
            addedAt: 1,
          ),
        );
    return server;
  }

  Future<Track> row(int id) =>
      (db.select(db.tracks)..where((t) => t.id.equals(id))).getSingle();
  Future<StoredTags> tagsOf(int id) async =>
      (await readStoredTags(db, [id]))[id]!;
  Future<UsableTrackEdit?> editOf(int id) async {
    final uid = (await row(id)).uid;
    return (await readTrackEditsByUids(db, [uid]))[uid] as UsableTrackEdit?;
  }

  AlbumKey keyOf(Track t) => AlbumKey(t.albumArtistKey!, t.albumTitleKey!);

  /// Everything the row, its names and its details hold, but `updated_at`.
  Future<Object> image(int id) async {
    final s = await tagsOf(id);
    return [
      s.track.toJson()..remove('updatedAt'),
      for (final t in TrackNameTable.values) s.namesOf(t).toString(),
      s.details?.toJson(),
    ].toString();
  }

  TrackEditOp op(int id, Map<F, String?> set, [Set<F> unlock = const {}]) =>
      TrackEditOp(TrackId(id), set: set, unlock: unlock);

  const full = TagFields(
    title: 'Song',
    artists: ['A feat. B'],
    album: 'Disc',
    albumArtists: ['Owner X', 'Owner Y'],
    genres: ['Rock; Pop'],
    composers: ['C & D'],
    year: 2019,
    releaseDate: '2019-05-01',
    trackNo: 3,
    trackTotal: 9,
    discNo: 1,
    discTotal: 2,
    titleSort: 'Zong',
    artistSort: 'Sorted A',
    albumSort: 'Sorted Disc',
    detectedLanguage: 'en',
    comment: 'Hi',
    description: 'Text',
    durationMs: 200000,
    bitrate: 320,
    codec: 'FLAC',
    releaseTypes: ['live'],
    mbAlbumId: 'mb-1',
    rgTrackGain: -3.5,
    rgTrackPeak: 0.9,
  );

  test(
    'an edit changes only its field; unlocking gives the row back',
    () async {
      final id = await add('x/a.flac', full);
      await passes();
      final before = await image(id);

      final saved = await service().save([
        op(id, {F.title: ' New ', F.trackNo: '3', F.comment: 'Hi'}),
      ]);
      expect(saved.saved, [TrackId(id)]);
      var t = await row(id);
      expect((t.title, t.titleSearch, t.titleSort), ('New', 'new', 'new'));
      expect(
        (t.artist, t.trackNo, t.durationMs, t.codec),
        ('A feat. B', 3, 200000, 'FLAC'),
      );
      // Values equal to the current ones created no edit.
      expect((await editOf(id))!.edits, TrackEdits({F.title: 'New'}));

      // Every field at once, then all back.
      await service().save([
        op(id, {
          for (final f in F.values)
            f: switch (f) {
              F.releaseDate => '2001-02-03',
              F.trackNo || F.trackTotal || F.discNo || F.discTotal => '7',
              F.language => 'vi',
              _ => null,
            },
        }),
      ]);
      t = await row(id);
      // A cleared title shows the file name.
      expect(
        (t.title, t.artist, t.album, t.albumTitleKey),
        ('a', null, null, null),
      );
      expect((t.year, t.language, t.languageDetected), (2001, 'vie', 0));
      final extra = decodeExtraTags((await tagsOf(id)).details!.extraTags);
      expect(
        (extra.releaseDate, extra.description, extra.rgTrackGain),
        ('2001-02-03', null, -3.5),
      );

      await service().save([op(id, const {}, F.values.toSet())]);
      expect(await image(id), before);
      expect(await editOf(id), isNull);
    },
  );

  test('retyping the original keeps an edited field locked', () async {
    final id = await add('a.flac', full);
    await service().save([
      op(id, {F.title: 'Mine'}),
    ]);
    await service().save([
      op(id, {F.title: 'Song'}),
    ]);
    expect((await editOf(id))!.edits[F.title], 'Song');
    expect((await editOf(id))!.source!.title, 'Song');
    // The same save twice is no change.
    final again = await service().save([
      op(id, {F.title: 'Song'}),
    ]);
    expect(again.saved, isEmpty);

    // Typing the shown file name of a cleared title is an edit too.
    await service().save([
      op(id, {F.title: null}),
    ]);
    expect((await row(id)).title, 'a');
    await service().save([
      op(id, {F.title: 'a'}),
    ]);
    expect((await editOf(id))!.edits[F.title], 'a');
  });

  test(
    'several artist names stay as stored when another field changes',
    () async {
      final id = await add(
        'a.flac',
        const TagFields(
          title: 'T',
          artists: ['Earth, Wind & Fire', 'X/Y'],
          album: 'Al',
        ),
      );
      final before = (await tagsOf(id)).namesOf(TrackNameTable.artists);
      expect(before.map((n) => n.name), ['Earth, Wind & Fire', 'X/Y']);
      await service().save([
        op(id, {F.comment: 'c'}),
      ]);
      final after = await tagsOf(id);
      expect(after.namesOf(TrackNameTable.artists), before);
      expect(after.details!.comment, 'c');
      expect(after.track.albumBaseArtistKey, 'earth, wind & fire');
    },
  );

  test('a failure in the middle leaves every song unchanged', () async {
    final a = await add('a.flac', full), b = await add('b.flac', full);
    final before = [await image(a), await image(b)];
    await expectLater(
      service().save([
        op(a, {F.title: 'New'}),
        op(b, {F.description: 'x' * 5000}),
      ]),
      throwsA(
        isA<TrackEditRefused>()
            .having((e) => e.trackId, 'song', TrackId(b))
            .having(
              (e) => e.error,
              'error',
              TrackEditsEncodeError.descriptionTooLong,
            ),
      ),
    );
    expect([await image(a), await image(b)], before);
    expect(await db.select(db.trackEdits).get(), isEmpty);

    // A row that fails to write undoes the ones before it.
    await db.customStatement(
      'CREATE TRIGGER fail_b BEFORE UPDATE OF title ON tracks '
      "WHEN NEW.id = $b BEGIN SELECT RAISE(ABORT, 'no'); END",
    );
    await expectLater(
      service().save([
        op(a, {F.title: 'New'}),
        op(b, {F.title: 'New'}),
      ]),
      throwsA(anything),
    );
    expect([await image(a), await image(b)], before);
    expect(await db.select(db.trackEdits).get(), isEmpty);
  });

  test('songs that cannot be edited are skipped with the reason', () async {
    final ok = await add('ok.flac', full);
    final missing = await add('gone.flac', full);
    final excluded = await add('out.flac', full);
    final damaged = await add('bad.flac', full);
    await markTracksMissing(db, [missing], 5);
    await db.customUpdate(
      'UPDATE tracks SET excluded_at = 5 WHERE id = $excluded',
      updates: {db.tracks},
    );
    await db.customInsert(
      'INSERT INTO track_edits VALUES (?, ?, NULL, ?, 99, 1)',
      variables: [
        Variable.withString((await row(damaged)).uid),
        Variable.withString('{"v":99}'),
        Variable.withString('file'),
      ],
    );
    final result = await service().save([
      for (final id in [ok, missing, excluded, damaged, 999])
        op(id, {F.title: 'New'}),
    ]);
    expect(result.saved, [TrackId(ok)]);
    expect(result.skipped, {
      TrackId(missing): TrackEditSkip.missing,
      TrackId(excluded): TrackEditSkip.notInLibrary,
      TrackId(damaged): TrackEditSkip.unreadableEdits,
      const TrackId(999): TrackEditSkip.gone,
    });
    expect((await row(missing)).title, 'Song');

    await db.customUpdate(
      'UPDATE sources SET deleted_at = 5 WHERE id = ${folder.sourceId}',
      updates: {db.sources},
    );
    final late = await service().save([
      op(ok, {F.title: 'Later'}),
    ]);
    expect(late.skipped, {TrackId(ok): TrackEditSkip.gone});
  });

  test('bad values are refused before anything is read', () {
    for (final (field, value) in [
      (F.trackNo, 'abc'),
      (F.trackNo, '0'),
      (F.releaseDate, 'soon'),
      (F.language, 'klingon'),
    ]) {
      expect(() => op(1, {field: value}), throwsArgumentError);
    }
    expect(() => op(1, {F.title: 'a'}, {F.title}), throwsArgumentError);
    expect(op(1, {F.trackNo: ' '}).set, {F.trackNo: null});
    expect(op(1, {F.language: 'en'}).set, {F.language: 'eng'});
  });

  group('rebuilding keeps the scan state', () {
    test('an unread cloud song is still due for reading', () async {
      final id = await add('dir/01 - tears.flac', null);
      await service().save([
        op(id, {F.artist: 'Mine'}),
      ]);
      var t = await row(id);
      expect((t.title, t.artist, t.tagsVersion), ('01 - tears', 'Mine', 0));
      // The file name is not an original tag.
      expect((await editOf(id))!.source, isNull);

      await add(
        'dir/01 - tears.flac',
        const TagFields(title: 'Tears', artists: ['Real'], album: 'Al'),
      );
      t = await row(id);
      expect((t.title, t.artist, t.album), ('Tears', 'Mine', 'Al'));
      await service().save([
        op(id, const {}, {F.artist}),
      ]);
      expect((await row(id)).artist, 'Real');
    });

    test('unlocking before the first read empties the field', () async {
      final id = await add('dir/a.flac', null);
      final before = await image(id);
      await service().save([
        op(id, {F.artist: 'Mine', F.title: 'Typed'}),
      ]);
      await service().save([
        op(id, const {}, {F.artist}),
      ]);
      final t = await row(id);
      expect((t.title, t.artist), ('Typed', null));
      await service().save([
        op(id, const {}, {F.title}),
      ]);
      expect(await image(id), before);
    });

    test(
      'an original too large to store is read from the file again',
      () async {
        final long = 'é' * 9000;
        final id = await add('a.flac', TagFields(title: 'T', comment: long));
        await service().save([
          op(id, {F.comment: 'short', F.title: 'Mine'}),
        ]);
        expect((await editOf(id))!.source, isNull);
        expect((await row(id)).tagsVersion, tagsPassVersion);
        await service().save([
          op(id, const {}, {F.comment}),
        ]);
        final s = await tagsOf(id);
        expect(s.details!.comment, isNull);
        expect((s.track.title, s.track.tagsVersion), ('Mine', 0));
      },
    );

    test('errors, lyrics links, covers and audio stay', () async {
      final id = await add('a.flac', full);
      await db.customUpdate(
        "UPDATE tracks SET scan_error = 'io', cover_key = 'k', "
        'cover_scan_version = 4, keys_version = 1, tags_version = 2, '
        'rating = 80 WHERE id = $id',
        updates: {db.tracks},
      );
      await upsertTrackDetails(
        db,
        TrackDetailsCompanion(
          trackId: Value(id),
          lrcLocator: const Value('a.lrc'),
          lrcRevision: const Value('1:1'),
        ),
      );
      final before = await row(id);
      await service().save([
        op(id, {F.title: 'New', F.comment: null}),
      ]);
      final s = await tagsOf(id);
      final t = s.track;
      expect(
        (
          t.scanError,
          t.coverKey,
          t.coverScanVersion,
          t.keysVersion,
          t.tagsVersion,
          t.rating,
          t.revision,
          t.status,
          t.addedAt,
        ),
        ('io', 'k', 4, 1, 2, 80, before.revision, before.status, 1000),
      );
      expect((s.details!.lrcLocator, s.details!.comment), ('a.lrc', null));
    });
  });

  test('a later save keeps ReplayGain filled in meanwhile', () async {
    final id = await add(
      'so-1',
      const TagFields(title: 'T'),
      sourceId: await addServer(),
    );
    await service().save([
      op(id, {F.title: 'Mine'}),
    ]);
    await upsertTrackDetails(
      db,
      TrackDetailsCompanion(
        trackId: Value(id),
        extraTags: Value(
          updateExtraTagsReplayGain(null, rgTrackGain: -7.2, rgTrackPeak: 0.5),
        ),
      ),
    );
    await service().save([
      op(id, {F.comment: 'c'}),
    ]);
    final extra = decodeExtraTags((await tagsOf(id)).details!.extraTags);
    expect((extra.rgTrackGain, extra.rgTrackPeak), (-7.2, 0.5));
  });

  test(
    'a Subsonic original too large to store is read from the server again',
    () async {
      final id = await add(
        'so-1',
        TagFields(title: 'T', comment: 'é' * 9000),
        sourceId: await addServer(),
      );
      await service().save([
        op(id, {F.comment: 'short'}),
      ]);
      expect((await editOf(id))!.source, isNull);
      expect((await row(id)).revision, '10:100');
      await service().save([
        op(id, const {}, {F.comment}),
      ]);
      expect((await row(id)).revision, isNull);
    },
  );

  group('a source is asked by what it can do', () {
    /// A source with no file names that refreshes its songs, one this build
    /// does not have, and the real ones.
    CloudSourceTraits? traitsOf(String kind) => kind == 'x-refresh'
        ? CloudSourceTraits(
            browseView: CloudBrowseView.values.first,
            savesCollections: false,
            scansIntoLibrary: false,
            hasFileNames: false,
            refreshesSongs: true,
          )
        : testTraitsOf(kind);

    /// A read song with a saved edit whose original was too large to store.
    Future<int> edited([String? kind]) async {
      final id = await add(
        'a.flac',
        TagFields(title: 'T', comment: 'é' * 9000),
        sourceId: kind == null ? null : await addServer(kind: kind),
      );
      await service(traitsOf: traitsOf).save([
        op(id, {F.comment: 'short', F.title: 'Mine'}),
      ]);
      expect((await editOf(id))!.source, isNull);
      return id;
    }

    Future<void> takeBack(int id, F field) => service(traitsOf: traitsOf).save([
      op(id, const {}, {field}),
    ]);

    test('a local song shows its file name again', () async {
      final id = await edited();
      await takeBack(id, F.title);
      final s = await tagsOf(id);
      expect(
        (s.track.title, s.details!.comment, s.track.tagsVersion),
        ('a', 'short', 0),
      );
    });

    for (final kind in [SourceKind.webdav, 'x-gone']) {
      test('a $kind song is marked for a read', () async {
        final id = await edited(kind);
        await takeBack(id, F.comment);
        final s = await tagsOf(id);
        expect(
          (
            s.details!.comment,
            s.track.title,
            s.track.tagsVersion,
            s.track.revision,
          ),
          (null, 'Mine', 0, '10:100'),
        );
      });
    }

    test('a source that refreshes its songs loses the revision', () async {
      final id = await edited('x-refresh');
      await takeBack(id, F.comment);
      final t = await row(id);
      expect((t.revision, t.tagsVersion), (null, tagsPassVersion));
    });

    test('a plugin song is not marked: nothing reads it again', () async {
      final id = await edited(SourceKind.plugin);
      await takeBack(id, F.comment);
      final t = await row(id);
      expect((t.revision, t.tagsVersion), ('10:100', tagsPassVersion));
    });

    for (final (kind, stored) in [
      (SourceKind.webdav, 'file'),
      ('x-refresh', 'subsonic'),
      ('x-gone', 'file'),
    ]) {
      test('the edit of a $kind song is stored as $stored', () async {
        await edited(kind);
        final saved = await db.select(db.trackEdits).getSingle();
        expect(saved.sourceKind, stored);
      });
    }

    test(
      'a song of a source this build does not have keeps its title',
      () async {
        final id = await add(
          'a.flac',
          full,
          sourceId: await addServer(kind: 'x-gone'),
        );
        await passes();
        final before = await image(id);
        final cleared = await service().save([
          op(id, {F.title: null}),
        ]);
        expect(cleared.saved, isEmpty);
        await service().save([
          op(id, {F.artist: 'Z'}),
        ]);
        await takeBack(id, F.artist);
        expect(await image(id), before);
      },
    );
  });

  test('a Subsonic song goes back to the server values', () async {
    final id = await add('so-1', full, sourceId: await addServer());
    await passes();
    final before = await image(id);
    await service().save([
      op(id, {F.title: 'Mine', F.artist: 'Z'}),
    ]);
    final uid = (await row(id)).uid;
    final kind = await db
        .customSelect(
          'SELECT source_kind FROM track_edits WHERE track_uid = ?',
          variables: [Variable.withString(uid)],
        )
        .getSingle();
    expect(kind.read<String>('source_kind'), 'subsonic');

    // No file name to show: clearing the title gives the server's back.
    await service().save([
      op(id, {F.title: null}),
    ]);
    expect((await row(id)).title, 'Song');
    expect((await editOf(id))!.edits, TrackEdits({F.artist: 'Z'}));

    await service().save([
      op(id, const {}, {F.artist}),
    ]);
    expect(await image(id), before);
    expect(await editOf(id), isNull);
  });

  group('albums', () {
    TagFields song(
      String title, {
      String artist = 'A',
      String album = 'Al',
      int? year,
      List<String> owners = const [],
    }) => TagFields(
      title: title,
      artists: [artist],
      album: album,
      year: year,
      albumArtists: owners,
    );
    Future<String> cover(AlbumKey k) async {
      await setCustomCover(db, CustomCoverKinds.album, k.encode(), 'c-$k');
      return 'c-$k';
    }

    Future<String?> coverOf(AlbumKey k) =>
        customCoverKey(db, CustomCoverKinds.album, k.encode());

    test('a folder album stays one album when one year changes', () async {
      final a = await add('d/1.flac', song('1'));
      final b = await add('d/2.flac', song('2', artist: 'B'));
      await passes();
      final key = keyOf(await row(a));
      expect(key.isVa, isTrue);
      await service().save([
        op(a, {F.releaseDate: '1999'}),
      ]);
      expect([keyOf(await row(a)), keyOf(await row(b))], [key, key]);
      expect((await tagsOf(a)).namesOf(TrackNameTable.albumArtists), isEmpty);
      expect((await row(a)).year, 1999);
    });

    test('a folder album is grouped even when the later pass fails', () async {
      final a = await add('d/1.flac', song('1'));
      final b = await add('d/2.flac', song('2', artist: 'B'));
      await passes();
      final key = keyOf(await row(a));
      TrackEditsService failing() =>
          service(run: (_) => throw StateError('killed after commit'));
      final noted = await failing().save([
        op(a, {F.comment: 'c'}),
      ]);
      expect(noted.mergedInto, isEmpty);
      expect([keyOf(await row(a)), keyOf(await row(b))], [key, key]);
      expect((await tagsOf(a)).namesOf(TrackNameTable.albumArtists), isEmpty);

      // A change that regroups is final at commit as well.
      await failing().save([
        for (final id in [a, b]) op(id, {F.album: 'New'}),
      ]);
      expect(
        [keyOf(await row(a)), keyOf(await row(b))],
        [AlbumKey(key.artistKey, 'new'), AlbumKey(key.artistKey, 'new')],
      );
    });

    test('a merge is counted when the target changes its key', () async {
      final a = await add('d/x.flac', song('x', album: 'Old'));
      await add('d/y.flac', song('y', artist: 'B'));
      await passes();
      final result = await service().save([
        op(a, {F.album: 'Al'}),
      ]);
      expect(keyOf(await row(a)).isVa, isTrue);
      expect(result.mergedInto, {keyOf(await row(a)): 1});
    });

    for (final (state, sql, follows) in [
      ('missing', "status = 'missing', missing_since = 5", false),
      ('a hidden duplicate', 'dup_hidden = 1', true),
      ('excluded', 'excluded_at = 5', true),
      ('removed', "status = 'hidden'", true),
    ]) {
      test('covers and a song that is $state', () async {
        final ids = [
          for (final n in ['1', '2', '3']) await add('d/$n.flac', song(n)),
        ];
        await passes();
        final old = keyOf(await row(ids.first));
        await cover(old);
        final artist = ArtistKey('a').encode();
        await setCustomCover(db, CustomCoverKinds.artist, artist, 'art');
        await db.customUpdate(
          'UPDATE tracks SET $sql WHERE id = ${ids.last}',
          updates: {db.tracks},
        );
        final result = await service().save([
          for (final id in ids.take(2)) op(id, {F.album: 'New', F.artist: 'Z'}),
        ]);
        expect(result.albumCoversMoved.keys, follows ? [old] : isEmpty);
        expect(await coverOf(old), follows ? isNull : isNotNull);
        expect(result.artistCoversMoved.keys, follows ? hasLength(1) : isEmpty);
        expect(
          await customCoverKey(db, CustomCoverKinds.artist, artist),
          follows ? isNull : 'art',
        );
      });
    }

    test('grouping by year and without album artists', () async {
      final a = await add('d/1.flac', song('1', year: 2000));
      final b = await add('e/2.flac', song('2', artist: 'B', year: 2000));
      grouping = const AlbumGrouping(byAlbumArtist: false, byYear: true);
      await passes();
      expect(keyOf(await row(a)), keyOf(await row(b)));
      await service().save([
        op(a, {F.releaseDate: '1999'}),
      ]);
      expect((await row(a)).albumTitleKey, 'al\u001Fy1999');
      expect((await row(b)).albumTitleKey, 'al\u001Fy2000');
    });

    test('a cover follows a renamed album, various artists included', () async {
      final a = await add('d/1.flac', song('1'));
      final b = await add('d/2.flac', song('2', artist: 'B'));
      await passes();
      final old = keyOf(await row(a));
      final image = await cover(old);
      final result = await service().save([
        for (final id in [a, b]) op(id, {F.album: 'New'}),
      ]);
      final now = keyOf(await row(a));
      expect(now.titleKey, 'new');
      expect(result.albumCoversMoved, {old: now});
      expect(result.albumCoversKept, isEmpty);
      expect((await coverOf(old), await coverOf(now)), (null, image));
    });

    test('a cover follows songs the passes regrouped around an edit', () async {
      final a = await add('d/1.flac', song('1'));
      await add('d/2.flac', song('2', artist: 'B'));
      await passes();
      final old = keyOf(await row(a));
      await cover(old);
      final result = await service().save([
        op(a, {F.artist: 'B'}),
      ]);
      expect(result.albumCoversMoved, {old: AlbumKey('b', 'al')});
      // The song that moved along shared the album before: not a merge.
      expect(result.mergedInto, isEmpty);
    });

    test('a split album keeps its cover on the old name', () async {
      final a = await add('d/1.flac', song('1'));
      final b = await add('d/2.flac', song('2'));
      await add('d/3.flac', song('3'));
      await passes();
      final old = keyOf(await row(a));
      final image = await cover(old);
      final part = await service().save([
        op(a, {F.album: 'New'}),
      ]);
      expect(part.albumCoversKept, {old});
      expect(part.albumCoversMoved, isEmpty);
      expect(await coverOf(old), image);
      final rest = await service().save([
        op(b, {F.album: 'Other'}),
      ]);
      expect(rest.albumCoversKept, {old});
      expect(await coverOf(old), image);
    });

    test(
      'two albums into one keep both covers; the merge is counted',
      () async {
        final a = await add('d/1.flac', song('1', album: 'One'));
        final b = await add('e/1.flac', song('1', album: 'Two'));
        await add('f/1.flac', song('1', album: 'Three'));
        await passes();
        final one = keyOf(await row(a)), two = keyOf(await row(b));
        await cover(one);
        await cover(two);
        final result = await service().save([
          for (final id in [a, b]) op(id, {F.album: 'Three'}),
        ]);
        final three = keyOf(await row(a));
        expect(result.mergedInto, {three: 2});
        expect(result.albumCoversKept, {one, two});
        expect(result.albumCoversMoved, isEmpty);
        expect(await coverOf(three), isNull);
      },
    );

    test('a target with its own cover keeps it', () async {
      final a = await add('d/1.flac', song('1', album: 'One'));
      final b = await add('e/1.flac', song('1', album: 'Two'));
      await passes();
      final one = keyOf(await row(a)), two = keyOf(await row(b));
      await cover(one);
      final image = await cover(two);
      final result = await service().save([
        op(a, {F.album: 'Two'}),
      ]);
      expect(result.albumCoversKept, {one});
      expect(await coverOf(two), image);
    });

    test('an artist cover follows a rename of all its songs only', () async {
      final a = await add('d/1.flac', song('1'));
      final b = await add('d/2.flac', song('2'));
      await passes();
      final old = ArtistKey('a'), now = ArtistKey('z');
      Future<String?> coverOfArtist(ArtistKey k) =>
          customCoverKey(db, CustomCoverKinds.artist, k.encode());
      await setCustomCover(db, CustomCoverKinds.artist, old.encode(), 'c');
      final part = await service().save([
        op(a, {F.artist: 'Z'}),
      ]);
      expect(part.artistCoversMoved, isEmpty);
      expect(part.artistCoversKept, isEmpty);
      expect(await coverOfArtist(old), 'c');
      final rest = await service().save([
        op(b, {F.artist: 'Z'}),
      ]);
      expect(rest.artistCoversMoved, {old: now});
      expect((await coverOfArtist(old), await coverOfArtist(now)), (null, 'c'));

      final split = await service().save([
        op(a, {F.artist: 'P'}),
        op(b, {F.artist: 'Q'}),
      ]);
      expect(split.artistCoversKept, {now});
      expect(await coverOfArtist(now), 'c');
    });

    Future<void> artistCover(String name) => setCustomCover(
      db,
      CustomCoverKinds.artist,
      ArtistKey(name).encode(),
      'c-$name',
    );
    Future<String?> artistCoverOf(String name) =>
        customCoverKey(db, CustomCoverKinds.artist, ArtistKey(name).encode());

    TagFields credit(
      List<String> artists, [
      List<String> composers = const [],
    ]) => TagFields(title: 'T', artists: artists, composers: composers);

    for (final (what, tags, set, covered, keeps) in [
      (
        'a removed artist, a renamed composer',
        credit(['A'], ['C']),
        {F.artist: null, F.composer: 'D'},
        'a',
        true,
      ),
      (
        'a removed composer, a renamed artist',
        credit(['A'], ['C']),
        {F.artist: 'B', F.composer: null},
        'c',
        true,
      ),
      (
        'a removed composer, a new album artist',
        credit(['A'], ['C']),
        {F.composer: null, F.albumArtist: 'B'},
        'c',
        true,
      ),
      (
        'two artists into one',
        credit(['Binz', 'Karik']),
        {F.artist: 'Touliver'},
        'karik',
        true,
      ),
      (
        'two tables with two targets',
        credit(['A'], ['A']),
        {F.artist: 'B', F.composer: 'D'},
        'a',
        true,
      ),
    ]) {
      test('artist covers: $what', () async {
        final id = await add('d/1.flac', tags);
        await artistCover(covered);
        final result = await service().save([op(id, set)]);
        expect(result.artistCoversMoved, isEmpty);
        expect(result.artistCoversKept, {if (keeps) ArtistKey(covered)});
        expect(await artistCoverOf(covered), 'c-$covered');
      });
    }

    for (final (what, sql) in [
      ('hidden duplicate', 'dup_hidden = 1'),
      ('missing file', "status = 'missing', missing_since = 5"),
    ]) {
      test('a target album with only a $what is not a merge', () async {
        final a = await add('d/1.flac', song('1', album: 'One'));
        final b = await add('e/2.flac', song('2', album: 'Two'));
        await passes();
        await db.customUpdate(
          'UPDATE tracks SET $sql WHERE id = $b',
          updates: {db.tracks},
        );
        final result = await service().save([
          op(a, {F.album: 'Two'}),
        ]);
        expect(result.mergedInto, isEmpty);
      });
    }

    for (final (what, set) in <(String, Map<F, String?>)>[
      ('a folder grouped album', {F.album: 'Mix'}),
      ('a cleared album', {F.album: null}),
      ('a various artists album artist', {F.albumArtist: 'Various Artists'}),
    ]) {
      test('artist covers: a rename together with $what follows', () async {
        final id = await add('d/1.flac', song('1'));
        await add('d/2.flac', song('2', artist: 'B', album: 'Mix'));
        await add('d/3.flac', song('3', artist: 'C', album: 'Mix'));
        await passes();
        await artistCover('a');
        final result = await service().save([
          op(id, {...set, F.artist: 'Z'}),
        ]);
        expect(
          (await tagsOf(id)).namesOf(TrackNameTable.albumArtists),
          isEmpty,
        );
        expect(result.artistCoversMoved, {ArtistKey('a'): ArtistKey('z')});
        expect(await artistCoverOf('z'), 'c-a');
      });
    }

    test('artist covers: an own album artist that goes away counts', () async {
      final id = await add(
        'd/1.flac',
        const TagFields(
          title: 'T',
          artists: ['A'],
          album: 'One',
          albumArtists: ['A'],
        ),
      );
      await artistCover('a');
      final result = await service().save([
        op(id, {F.artist: 'Z', F.album: null}),
      ]);
      expect(result.artistCoversMoved, isEmpty);
      expect(await artistCoverOf('a'), 'c-a');
    });

    test('artist covers: a rename in each table moves both', () async {
      final id = await add('d/1.flac', credit(['A'], ['C']));
      await artistCover('a');
      await artistCover('c');
      final result = await service().save([
        op(id, {F.artist: 'B', F.composer: 'D'}),
      ]);
      expect(result.artistCoversMoved, {
        ArtistKey('a'): ArtistKey('b'),
        ArtistKey('c'): ArtistKey('d'),
      });
    });

    test('artist covers: two songs merging names keep the cover', () async {
      final a = await add('d/1.flac', credit(['A']));
      final b = await add('d/2.flac', credit(['B']));
      await artistCover('a');
      final result = await service().save([
        op(a, {F.artist: 'C'}),
        op(b, {F.artist: 'C'}),
      ]);
      expect(result.artistCoversKept, {ArtistKey('a')});
      expect(await artistCoverOf('a'), 'c-a');
    });

    test('names without a cover are not looked up', () async {
      await db.close();
      final reads = _ArtistUseReads();
      db = AppDatabase(
        NativeDatabase.memory(setup: configureConnection).interceptWith(reads),
      );
      folder = await addScanFolder(db);
      final a = await add('d/1.flac', credit(['A', 'B'], ['C']));
      await service().save([
        op(a, {F.artist: 'Z', F.composer: null}),
      ]);
      expect(reads.count, 0);
    });

    test('a failed regrouping still reports the saved songs', () async {
      final a = await add('d/1.flac', song('1'));
      final result = await service(run: (_) => throw StateError('no')).save([
        op(a, {F.album: 'New'}),
      ]);
      expect(result.saved, [TrackId(a)]);
      expect((await row(a)).album, 'New');
    });
  });

  group('joining an existing album', () {
    TagFields song(
      String title, {
      String album = 'Al',
      String? id,
      int? year,
      String artist = 'A',
    }) => TagFields(
      title: title,
      artists: [artist],
      albumArtists: const ['A'],
      album: album,
      mbAlbumId: id,
      year: year,
      durationMs: 1000,
    );
    String byId(String id, [int? year]) =>
        ['al', if (year != null) 'y$year', 'm$id'].join(albumKeySeparator);
    Future<List<String>> keys(List<int> ids) async => [
      for (final id in ids) (await row(id)).albumTitleKey!,
    ];
    Future<String?> idOf(int id) async => (await row(id)).mbAlbumId;
    Future<TrackEditsSaved> rename(
      List<int> ids, [
      String album = 'Al',
      Map<AlbumKey, String?> albums = const {},
    ]) => service().save([
      for (final id in ids) op(id, {F.album: album}),
    ], albums: albums);
    Future<TrackEditNeedsAlbum> asked(Future<TrackEditsSaved> save) async {
      try {
        await save;
      } on TrackEditNeedsAlbum catch (e) {
        return e;
      }
      fail('saved without asking');
    }

    Future<Object> everything() async => [
      for (final t in await db.select(db.tracks).get()) t.toJson(),
      for (final r in await db.customSelect('SELECT * FROM track_edits').get())
        r.data,
    ].toString();

    test(
      'takes the id of the album, and gives it back on the way out',
      () async {
        final a = await add('a/1.flac', song('1', id: 'm1'));
        final b = await add('b/2.flac', song('2', album: 'Other', id: 'm2'));
        await passes();
        final result = await rename([b]);
        expect(await keys([a, b]), ['al', 'al']);
        expect(await idOf(b), 'm1');
        expect(result.mergedInto, {keyOf(await row(a)): 1});
        expect((await editOf(b))!.edits.fields, {F.album: 'Al'});

        // Another edit keeps the override.
        await service().save([
          op(b, {F.comment: 'c'}),
        ]);
        expect(await idOf(b), 'm1');
        expect((await editOf(b))!.edits.albumId, 'm1');

        // A rescan reads the tag again and keeps it too.
        await add('b/2.flac', song('2', album: 'Other', id: 'm2'));
        await passes();
        expect(
          [
            await idOf(b),
            ...await keys([b]),
          ],
          ['m1', 'al'],
        );

        await rename([b], 'Other');
        expect(await idOf(b), 'm2');
        expect((await editOf(b))!.edits.albumId, isNull);
        expect(await keys([a, b]), ['al', 'other']);
      },
    );

    test('back on the original name asks nothing and merges nothing', () async {
      final a = await add('a/1.flac', song('1', id: 'm1'));
      final b = await add('b/2.flac', song('2', id: 'm2'));
      await passes();
      final split = await keys([a, b]);
      await rename([b], 'Else');
      await rename([b]);
      expect(await idOf(b), 'm2');
      expect(await keys([a, b]), split);
    });

    test('a later save puts a lost override back in the row', () async {
      await add('a/1.flac', song('1', id: 'm1'));
      final b = await add('b/2.flac', song('2', album: 'Other', id: 'm2'));
      await passes();
      await rename([b]);
      await db.customStatement("UPDATE tracks SET mb_album_id = 'm2'");
      await service().save([
        op(b, {F.comment: 'c'}),
      ]);
      expect(await idOf(b), 'm1');
    });

    test('takes no id from an album without one', () async {
      final a = await add('a/1.flac', song('1'));
      final b = await add('b/2.flac', song('2', album: 'Other', id: 'm2'));
      await passes();
      await rename([b]);
      expect(await idOf(b), isNull);
      expect((await editOf(b))!.edits.albumId, '');
      expect(await keys([a, b]), ['al', 'al']);
      await add('b/2.flac', song('2', album: 'Other', id: 'm2'));
      expect(await idOf(b), isNull);
    });

    test(
      'asks between albums of one name and writes nothing until told',
      () async {
        final a = await add('a/1.flac', song('1', id: 'm1', year: 2001));
        final a2 = await add('a/2.flac', song('2', id: 'm1'));
        final c = await add('c/3.flac', song('3', id: 'm3'));
        final b = await add('b/4.flac', song('4', album: 'Other'));
        await passes();
        final split = await keys([a, a2, c]);
        expect(split, [byId('m1'), byId('m1'), byId('m3')]);
        final before = await everything();

        final question = (await asked(rename([b]))).questions.single;
        expect(await everything(), before);
        expect(question.trackIds, [TrackId(b)]);
        expect(question.target, AlbumKey('a', 'al'));
        expect(
          [
            for (final x in question.candidates)
              (x.key, x.title, x.artist, x.year, x.trackCount, x.duration),
          ],
          unorderedEquals([
            (
              keyOf(await row(a)),
              'Al',
              'A',
              2001,
              2,
              const Duration(seconds: 2),
            ),
            (
              keyOf(await row(c)),
              'Al',
              'A',
              null,
              1,
              const Duration(seconds: 1),
            ),
          ]),
        );

        final gone = await asked(
          rename([b], 'Al', {question.target: 'vanished'}),
        );
        expect(gone.questions.single.candidates, hasLength(2));
        expect(await everything(), before);

        await rename([b], 'Al', {question.target: 'm3'});
        expect(await idOf(b), 'm3');
        expect(await keys([a, a2, c, b]), [...split, split.last]);
      },
    );

    test('a song with no id never pulls albums of one name together', () async {
      final a = await add('a/1.flac', song('1', id: 'm1'));
      final c = await add('c/3.flac', song('3', id: 'm3'));
      final b = await add('b/4.flac', song('4', album: 'Other'));
      await passes();
      final split = await keys([a, c]);
      expect(split, [byId('m1'), byId('m3')]);
      final question = (await asked(rename([b]))).questions.single;
      await rename([b], 'Al', {question.target: null});
      expect((await idOf(b))!, startsWith(appAlbumIdPrefix));
      expect(await keys([a, c]), split);
      expect({
        ...await keys([a, c, b]),
      }, hasLength(3));
    });

    test('songs of several albums renamed to a new name make one', () async {
      final a = await add('a/1.flac', song('1', album: 'One', id: 'm1'));
      final b = await add('b/2.flac', song('2', album: 'Two', id: 'm2'));
      await passes();
      await rename([a, b], 'New');
      expect(await keys([a, b]), ['new', 'new']);
      expect([await idOf(a), await idOf(b)], [null, null]);
    });

    test('renaming a whole album keeps its id', () async {
      final a = await add('a/1.flac', song('1', id: 'm1'));
      final b = await add('a/2.flac', song('2', id: 'm1'));
      await passes();
      await rename([a, b], 'New');
      expect([await idOf(a), await idOf(b)], ['m1', 'm1']);
      expect((await editOf(a))!.edits.albumId, isNull);
    });

    test('by year, only the album of the same year counts', () async {
      grouping = const AlbumGrouping(byYear: true);
      final a = await add('a/1.flac', song('1', id: 'm1', year: 2001));
      final c = await add('c/3.flac', song('3', id: 'm3', year: 2002));
      final b = await add(
        'b/4.flac',
        song('4', album: 'Other', id: 'm4', year: 2002),
      );
      await passes();
      await rename([b]);
      expect(await idOf(b), 'm3');
      expect(keyOf(await row(b)), keyOf(await row(c)));
      expect(keyOf(await row(b)), isNot(keyOf(await row(a))));
    });

    group('filled from a lookup', () {
      Future<TagDraft> open(int id) async => TagDraft(
        (await DriftTagEditorStore(
          db,
          traitsOf: testTraitsOf,
        ).load([TrackId(id)])).songs,
      );

      /// The draft of song [id] with the release [album] filled in.
      Future<TagDraft> filled(int id, String album) async {
        final draft = await open(id);
        final release = SongRelease(
          album: album,
          albumArtists: const ['A'],
          date: '2001',
          trackNo: 4,
          trackTotal: 10,
        );
        fillSong(
          draft,
          songFillCells(
            draft,
            match: rankSongMatches(
              query: const SongQuery(title: 'Found', artist: 'A'),
              candidates: [
                SongCandidate(
                  id: 'r',
                  title: 'Found',
                  artists: const ['A'],
                  releases: [release],
                ),
              ],
            ).single,
            release: release,
          ),
        );
        return draft;
      }

      test('one album of that name: the song joins it', () async {
        final a = await add('a/1.flac', song('1', id: 'm1'));
        final b = await add('b/2.flac', song('2', album: 'Other', id: 'm2'));
        await passes();
        final draft = await filled(b, 'Al');
        await service().save(draft.ops());
        expect(await idOf(b), 'm1');
        expect(keyOf(await row(b)), keyOf(await row(a)));
      });

      test('several albums of that name: the save asks', () async {
        await add('a/1.flac', song('1', id: 'm1'));
        await add('a/2.flac', song('2', id: 'm3'));
        final b = await add('b/3.flac', song('3', album: 'Other', id: 'm2'));
        await passes();
        final draft = await filled(b, 'Al');
        final question = (await asked(service().save(draft.ops())))
            .questions
            .single;
        expect(question.candidates.map((c) => c.albumId), ['m1', 'm3']);
        expect(await idOf(b), 'm2');
        await service().save(draft.ops(), albums: {question.target: 'm3'});
        expect(await idOf(b), 'm3');
      });

      test('no album of that name: a new one', () async {
        final a = await add('a/1.flac', song('1', id: 'm1'));
        final b = await add('b/2.flac', song('2', album: 'Other', id: 'm2'));
        await passes();
        final draft = await filled(b, 'New');
        await service().save(draft.ops());
        expect((await row(b)).album, 'New');
        expect((await editOf(b))!.edits.albumId, isNull);
        expect(await idOf(b), 'm2');
        expect(keyOf(await row(b)), isNot(keyOf(await row(a))));
      });

      test('back to the album it came from: its own id again', () async {
        final a = await add('a/1.flac', song('1', id: 'm1'));
        final b = await add('b/2.flac', song('2', id: 'm2'));
        await passes();
        final split = await keys([a, b]);
        await rename([b], 'Else');
        final draft = await filled(b, 'Al');
        await service().save(draft.ops());
        expect(await idOf(b), 'm2');
        expect((await editOf(b))!.edits.albumId, isNull);
        expect(await keys([a, b]), split);
      });

      test('after saving and reopening, undo gives the originals', () async {
        final b = await add(
          'b/2.flac',
          song('Old', album: 'Other', id: 'm2', year: 1999),
        );
        await passes();
        await service().save((await filled(b, 'Al')).ops());
        // The title had text, so the fill left it.
        expect((await row(b)).title, 'Old');

        final draft = await open(b);
        for (final f in F.values) {
          if (draft.locked(f)) draft.undo(f);
        }
        await service().save(draft.ops());
        final t = await row(b);
        expect(
          (t.title, t.album, t.year, t.trackNo, t.trackTotal, t.mbAlbumId),
          ('Old', 'Other', 1999, null, null, 'm2'),
        );
        expect((await editOf(b))?.edits.fields ?? const {}, isEmpty);
      });
    });

    test('a folder album takes the song in', () async {
      TagFields loose(String artist, String album, String? id) => TagFields(
        title: artist,
        artists: [artist],
        album: album,
        mbAlbumId: id,
      );
      final a = await add('d/1.flac', loose('A', 'Al', 'm1'));
      final b = await add('d/2.flac', loose('B', 'Al', 'm1'));
      final c = await add('d/3.flac', loose('C', 'Other', 'm9'));
      await passes();
      await rename([c]);
      expect(await idOf(c), 'm1');
      expect({
        for (final id in [a, b, c]) keyOf(await row(id)),
      }, hasLength(1));
    });

    test('a server song keeps the id through the next read', () async {
      final server = await addServer();
      await add('a/1.flac', song('1', id: 'm1'));
      final b = await add('so-2', song('2', album: 'Other'), sourceId: server);
      await passes();
      await rename([b]);
      expect(await idOf(b), 'm1');
      await add('so-2', song('2', album: 'Other'), sourceId: server);
      expect(await idOf(b), 'm1');
    });

    TagFields loose(String artist, String? id) =>
        TagFields(title: artist, artists: [artist], album: 'Al', mbAlbumId: id);

    test('an answer keeps meaning its album when the keys change', () async {
      final a = await add('a/1.flac', song('1', id: 'm1'));
      await add('a/2.flac', song('2', id: 'm2'));
      final c = await add('c/3.flac', song('3'));
      final d = await add('d/4.flac', song('4', album: 'Other'));
      await passes();
      final ops = [
        op(c, {F.album: 'Else'}),
        op(d, {F.album: 'Al'}),
      ];
      final question = (await asked(service().save(ops))).questions.single;
      final chosen = question.candidates.first.albumId;
      expect(chosen, 'm1');
      await add('a/1.flac', song('1', album: 'Gone', id: 'm1'));
      await add('e/5.flac', song('5', id: 'm3'));
      await passes();
      // The key m1 had is now the key of m2.
      final again = await asked(
        service().save(ops, albums: {question.target: chosen}),
      );
      expect(again.questions.single.candidates.map((x) => x.albumId), [
        'm2',
        'm3',
      ]);
      expect((await row(a)).album, 'Gone');
      expect((await row(d)).album, 'Other');
    });

    test('the album without an id is an answer of its own', () async {
      // By year, so that the two candidates have different keys.
      grouping = const AlbumGrouping(byYear: true);
      await add('a/1.flac', song('1', id: 'm1', year: 2001));
      await add('a/2.flac', song('2', year: 2002));
      final b = await add(
        'b/3.flac',
        song('3', album: 'Other', id: 'm9', year: 2002),
      );
      await passes();
      final asking = await asked(
        rename([b], 'Al', {AlbumKey('a', 'al${albumKeySeparator}y2002'): 'x'}),
      );
      final question = asking.questions.single;
      expect(question.candidates.map((x) => x.albumId), ['']);
      await rename([b], 'Al', {question.target: ''});
      expect(await idOf(b), isNull);
      expect((await editOf(b))!.edits.albumId, '');
    });

    test('a song going back counts when albums are split', () async {
      final x = await add('a/1.flac', song('1', id: 'm1'));
      final y = await add('a/2.flac', song('2', id: 'm2'));
      final z = await add('b/3.flac', song('3', album: 'Other'));
      await passes();
      final split = await keys([x, y]);
      await rename([x], 'Q');
      await rename([y], 'R');
      await service().save([
        op(x, const {}, {F.album}),
        op(y, const {}, {F.album}),
        op(z, {F.album: 'Al'}),
      ]);
      expect(await keys([x, y]), split);
      expect(await idOf(z), startsWith(appAlbumIdPrefix));
    });

    for (final byAlbumArtist in [true, false]) {
      test('unlocking the album after an artist edit goes back '
          '(by album artist: $byAlbumArtist)', () async {
        grouping = AlbumGrouping(byAlbumArtist: byAlbumArtist);
        final ids = [
          await add('d/1.flac', loose('B', 'm1')),
          await add('d/2.flac', loose('C', 'm1')),
          await add('d/3.flac', loose('A', 'm2')),
        ];
        await passes();
        final split = await keys(ids);
        await service().save([
          op(ids[2], {F.artist: 'Z', F.album: 'Q'}),
        ]);
        await service().save([
          op(ids[2], const {}, {F.album}),
        ]);
        expect(await idOf(ids[2]), 'm2');
        expect(await keys(ids), split);
      });
    }

    test('giving a folder album song an album artist moves it', () async {
      final a = await add('d/1.flac', loose('A', 'm9'));
      await add('d/2.flac', loose('B', 'm9'));
      await add('a/1.flac', song('1', id: 'm1'));
      await add('a/2.flac', song('2', id: 'm3'));
      await passes();
      final question = (await asked(
        service().save([
          op(a, {F.albumArtist: 'A'}),
        ]),
      )).questions.single;
      expect(question.candidates.map((x) => x.albumId), ['m1', 'm3']);
    });

    test('a song no edit places in an album is given none', () async {
      final a = await add('a/1.flac', song('1', id: 'm1'));
      await add('a/2.flac', song('2', id: 'm2'));
      final b = await add('b/3.flac', song('3', album: 'Other'));
      await passes();
      final tags = (await readStoredTags(db, [b]))[b]!;
      // Its row moves although no edit holds a field of the album, and with
      // the original unknown nothing says that it is back.
      await db.customStatement(
        "UPDATE tracks SET album = 'Al', album_title_key = 'al', "
        "album_base_title_key = 'al' WHERE id IN ($a, $b)",
      );
      final given = <String?>[];
      await assignAlbumIds(
        db,
        [
          EditedSong(
            tags: tags,
            rebuilder: TagTrackRebuilder(() => LibraryReadRules.defaults),
            originalAlbumId: null,
            source: null,
            decidesAlbum: false,
            albumId: null,
            saveAlbumId: (id) async => given.add(id),
          ),
        ],
        grouping: grouping,
        titles: {'al', 'other'},
        choices: const {},
        now: 1,
      );
      expect(given, isEmpty);
      expect(await idOf(b), isNull);
    });

    for (final ids in [
      [null],
      ['m5', 'm6'],
      ['m5', null],
    ]) {
      test('by year, songs with ids $ids leave other years split', () async {
        grouping = const AlbumGrouping(byYear: true);
        final a = await add('a/1.flac', song('1', id: 'm1', year: 2001));
        final c = await add('c/3.flac', song('3', id: 'm3', year: 2001));
        final moved = [
          for (final (i, id) in ids.indexed)
            await add('b/$i.flac', song('b$i', album: 'B$i', id: id)),
        ];
        await passes();
        final split = [byId('m1', 2001), byId('m3', 2001)];
        expect(await keys([a, c]), split);
        await rename(moved);
        await passes();
        expect(await keys([a, c]), split);
        final own = (await idOf(moved.first))!;
        expect(own, startsWith(appAlbumIdPrefix));
        expect((await keys(moved)).toSet(), {
          albumTitleKeyWith(
            baseTitleKey: 'al',
            byYear: true,
            mbAlbumId: groupKey(own),
          ),
        });
      });
    }

    test('an artist edit that moves no album keeps the id', () async {
      grouping = const AlbumGrouping(byAlbumArtist: false);
      final a = await add('a/1.flac', loose('A', 'm1'));
      final c = await add('c/3.flac', loose('C', 'm3'));
      await passes();
      await service().save([
        op(c, {F.artist: 'Z'}),
      ]);
      expect((await idOf(c), (await editOf(c))!.edits.albumId), ('m3', null));
      expect(await keys([a, c]), [byId('m1'), byId('m3')]);
    });

    test('an artist edit inside a folder album asks nothing', () async {
      final ids = [
        for (final (i, id) in ['m1', 'm1', 'm3', 'm3'].indexed)
          await add('d/$i.flac', loose('A$i', id)),
      ];
      await passes();
      await service().save([
        op(ids[2], {F.artist: 'Z'}),
      ]);
      expect(await idOf(ids[2]), 'm3');
      expect(await keys(ids), [byId('m1'), byId('m1'), byId('m3'), byId('m3')]);
    });

    test('a saved song that does not move is a member of its album', () async {
      final a = await add('a/1.flac', song('1', id: 'm1'));
      final c = await add('c/3.flac', song('3', id: 'm3'));
      final b = await add('b/4.flac', song('4', album: 'Other'));
      await passes();
      final question = (await asked(
        service().save([
          for (final id in [a, b]) op(id, {F.album: 'Al', F.genre: 'G'}),
        ]),
      )).questions.single;
      expect(question.trackIds, [TrackId(b)]);
      expect(question.candidates.map((x) => x.key.titleKey), [
        byId('m1'),
        byId('m3'),
      ]);
      expect(await keys([a, c]), [byId('m1'), byId('m3')]);
    });

    test('a saved song that does not move keeps its id', () async {
      final a = await add('a/1.flac', song('1', id: 'm1'));
      final b = await add('b/2.flac', song('2', album: 'Other'));
      await passes();
      await service().save([
        for (final id in [a, b]) op(id, {F.album: 'Al', F.genre: 'G'}),
      ]);
      expect([await idOf(a), await idOf(b)], ['m1', 'm1']);
      expect((await editOf(a))!.edits.albumId, isNull);
      expect(await keys([a, b]), ['al', 'al']);
    });

    test('a comment saved along a move keeps the override', () async {
      final a = await add('a/1.flac', song('1', id: 'm1'));
      final x = await add('x/2.flac', song('2', album: 'Other', id: 'm2'));
      final y = await add('y/3.flac', song('3', album: 'Mine', id: 'm3'));
      await passes();
      await rename([x]);
      await rename([a], 'Gone');
      await service().save([
        op(x, {F.comment: 'c'}),
        op(y, {F.album: 'Al'}),
      ]);
      expect([await idOf(x), await idOf(y)], ['m1', 'm1']);
      expect((await editOf(x))!.edits.albumId, 'm1');
    });

    test('splitting albums of one key offers each of them', () async {
      final a = await add('a/1.flac', song('1', id: 'm1'));
      final a2 = await add('a/2.flac', song('2', id: 'm2'));
      final c = await add('c/3.flac', song('3'));
      final d = await add('d/4.flac', song('4', album: 'Other'));
      await passes();
      expect(await keys([a, a2, c]), ['al', 'al', 'al']);
      final ops = [
        op(c, {F.album: 'Else'}),
        op(d, {F.album: 'Al'}),
      ];
      final question = (await asked(service().save(ops))).questions.single;
      // Both had the same key, under which the cover of the two is.
      expect(question.candidates.map((x) => x.key), [
        AlbumKey('a', 'al'),
        AlbumKey('a', 'al'),
      ]);
      expect(question.candidates.map((x) => x.albumId), ['m1', 'm2']);
      expect(question.candidates.map((x) => x.coverTrackId), [
        TrackId(a),
        TrackId(a2),
      ]);
      await service().save(
        ops,
        albums: {question.target: question.candidates.last.albumId},
      );
      expect(await idOf(d), 'm2');
      expect(await keys([a, a2, d]), [byId('m1'), byId('m2'), byId('m2')]);
    });

    for (final comment in [false, true]) {
      test('unlocking the last album field drops the override '
          '(comment kept: $comment)', () async {
        final a = await add('a/1.flac', song('1', id: 'm1'));
        final b = await add('b/2.flac', song('2', album: 'Other', id: 'm2'));
        await passes();
        await rename([b]);
        if (comment) {
          await service().save([
            op(b, {F.comment: 'c'}),
          ]);
        }
        // The file is retagged to the name the edit gave it.
        await add('b/2.flac', song('2', id: 'm2'));
        await passes();
        await service().save([
          op(b, const {}, {F.album}),
        ]);
        expect(await idOf(b), 'm2');
        expect((await editOf(b))?.edits.albumId, isNull);
        expect(await editOf(b), comment ? isNotNull : isNull);
        await add('b/2.flac', song('2', id: 'm2'));
        await passes();
        expect(await keys([a, b]), [byId('m1'), byId('m2')]);
      });
    }

    for (final unlock in [false, true]) {
      test('an override of an unread song leaves no id behind '
          '(unlock: $unlock)', () async {
        await add('a/1.flac', song('1', id: 'm1'));
        final b = await add('b/2.flac', null);
        await passes();
        await service().save([
          op(b, {F.album: 'Al', F.albumArtist: 'A'}),
        ]);
        expect(await idOf(b), 'm1');
        await service().save([
          unlock
              ? op(b, const {}, {F.album, F.albumArtist})
              : op(b, {F.album: 'New'}),
        ]);
        expect(await idOf(b), isNull);
        expect((await row(b)).tagsVersion, 0);
      });
    }

    test('a hidden song is no candidate', () async {
      await add('a/1.flac', song('1', id: 'm1'));
      final c = await add('c/3.flac', song('3', id: 'm3'));
      final b = await add('b/4.flac', song('4', album: 'Other'));
      await passes();
      await db.customStatement(
        'UPDATE tracks SET dup_hidden = 1, lib = 0 WHERE id = $c',
      );
      await rename([b]);
      expect(await idOf(b), 'm1');
    });

    test('every new name with several albums asks', () async {
      for (final artist in ['A', 'B']) {
        for (final id in ['1', '3']) {
          await add('$artist$id.flac', loose(artist, '$artist$id'));
        }
      }
      grouping = const AlbumGrouping();
      final moved = [
        for (final artist in ['A', 'B'])
          await add(
            'n/$artist/x.flac',
            TagFields(artists: [artist], album: 'Other'),
          ),
      ];
      await passes();
      final e = await asked(rename(moved));
      expect(
        e.questions.map((q) => (q.target.artistKey, q.candidates.length)),
        [('a', 2), ('b', 2)],
      );
    });

    test('an answer naming an album that is gone asks again', () async {
      await add('a/1.flac', song('1', id: 'm1'));
      await add('c/3.flac', song('3', id: 'm3'));
      final b = await add('b/4.flac', song('4', album: 'Other'));
      await passes();
      final question = (await asked(rename([b]))).questions.single;
      await add('c/3.flac', song('3', album: 'Gone', id: 'm3'));
      await passes();
      final again = await asked(rename([b], 'Al', {question.target: 'm3'}));
      expect(again.questions.single.candidates, hasLength(1));
      expect((await row(b)).album, 'Other');
    });
  });

  for (final (column, value) in [
    ('album_base_artist_key', "'x'"),
    ('album_base_title_key', "'x'"),
    ('album_artist_key', "'x'"),
    ('album_title_key', "'x'"),
    ('year', '1999'),
    ('mb_album_id', "'x'"),
    ('album_artist', "'A'"),
  ]) {
    test('a regrouping skips a row whose $column changed', () async {
      final hook = _AfterArtistRead();
      await db.close();
      db = AppDatabase(
        NativeDatabase.memory(setup: configureConnection).interceptWith(hook),
      );
      folder = await addScanFolder(db);
      TagFields loose(String artist) =>
          TagFields(title: artist, artists: [artist], album: 'Al');
      final a = await add('d/1.flac', loose('A'));
      await add('d/2.flac', loose('B'));
      Future<(String?, String?)> finalKeys() async {
        final t = await row(a);
        return (t.albumArtistKey, t.albumTitleKey);
      }

      late (String?, String?) injected;
      hook.run = () async {
        await db.customStatement(
          'UPDATE tracks SET $column = $value WHERE id = $a',
        );
        injected = await finalKeys();
        return null;
      };
      await passes({'al'});
      expect(hook.run, isNull);
      expect(await finalKeys(), injected);
    });
  }

  test('a regrouping under way leaves a saved song alone', () async {
    final hook = _AfterArtistRead();
    await db.close();
    db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection).interceptWith(hook),
    );
    folder = await addScanFolder(db);
    // A folder album not grouped yet: the pass is about to move both songs.
    TagFields loose(String artist) =>
        TagFields(title: artist, artists: [artist], album: 'Al');
    final a = await add('d/1.flac', loose('A'));
    await add('d/2.flac', loose('B'));
    hook.run = () => service().save([
      op(a, {F.albumArtist: 'Owner'}),
    ]);
    await passes();
    expect(hook.run, isNull);
    expect((await row(a)).albumArtistKey, 'owner');
    expect(
      (await tagsOf(a)).namesOf(TrackNameTable.albumArtists).map((n) => n.name),
      ['Owner'],
    );
  });

  test('albums are grouped again after the commit', () async {
    final a = await add('d/1.flac', full);
    final runs = <Set<String>>[];
    await service(run: (titles) async => runs.add(titles)).save([
      op(a, {F.album: 'New'}),
    ]);
    expect(runs.single, contains('new'));
  });

  test('the app groups saved albums by the current settings', () {
    const wanted = AlbumGrouping(byAlbumArtist: false, byYear: true);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        currentAlbumGroupingProvider.overrideWithValue(wanted),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(trackEditsServiceProvider).grouping(), wanted);
  });

  test('a save tells the watchers of the name lists', () async {
    final id = await add('a.flac', full);
    final seen = <List<String>>[];
    final sub = db
        .select(db.trackArtists)
        .watch()
        .listen((rows) => seen.add([for (final r in rows) r.artistName]));
    addTearDown(sub.cancel);
    await pumpEventQueue();
    await service().save([
      op(id, {F.artist: 'Mine'}),
    ]);
    await pumpEventQueue();
    expect(seen.last, ['Mine']);
  });

  test('the app saves plugin songs with the plugin rebuilder', () {
    const plugin = TagTrackRebuilder(_rules);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        pluginTrackRebuilderProvider.overrideWithValue(plugin),
      ],
    );
    addTearDown(container.dispose);
    final rebuilderOf = container.read(trackEditsServiceProvider).rebuilderOf;
    expect(rebuilderOf(SourceKind.plugin), same(plugin));
    expect(rebuilderOf(SourceKind.local), isNot(same(plugin)));
  });

  test('a cloud listing keeps the lyrics link of a kept row', () async {
    final id = await add('a.flac', full);
    await upsertTrackEdit(
      db,
      trackUid: (await row(id)).uid,
      edits: TrackEdits({F.title: 'Mine'}),
      sourceKind: TrackEditSourceKind.file,
      now: 1,
    );
    await upsertTrackDetails(
      db,
      TrackDetailsCompanion(
        trackId: Value(id),
        lrcLocator: const Value('a.lrc'),
      ),
    );
    await writeBatch(db, folder.sourceId, [
      PendingSnapshotWrite(
        PendingTrackSnapshot(
          sourceId: folder.sourceId,
          sourceUid: folder.sourceUid,
          locator: 'a.flac',
          relPath: 'a.flac',
          mtimeMs: 11,
          sizeBytes: 100,
          revision: '11:100',
          read: const TagRead(path: 'a.flac'),
          now: 2000,
          tagsVersion: 0,
          stored: StoredTrackRow(
            id: id,
            locator: 'a.flac',
            status: TrackStatus.present,
            hasDetails: true,
          ),
          preserveLrcOnDetails: true,
        ),
      ),
    ]);
    expect((await tagsOf(id)).details!.lrcLocator, 'a.lrc');
  });

  test('screens watching the tables see a save', () async {
    final id = await add('a.flac', full);
    final titles = <String>[];
    final sub =
        (db.select(db.tracks)..orderBy([(t) => OrderingTerm(expression: t.id)]))
            .watch()
            .listen((rows) => titles.add(rows.single.title));
    addTearDown(sub.cancel);
    await pumpEventQueue();
    await service().save([
      op(id, {F.title: 'New'}),
    ]);
    await pumpEventQueue();
    expect(titles.first, 'Song');
    expect(titles.last, 'New');
  });
}

LibraryReadRules _rules() => LibraryReadRules.defaults;
