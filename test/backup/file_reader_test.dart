import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/undo_break.dart';
import 'package:hilody/src/backup/data/backup_copy.dart';
import 'package:hilody/src/backup/data/backup_file_reader.dart';
import 'package:hilody/src/backup/domain/backup_columns.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/domain/backup_import.dart';
import 'package:hilody/src/backup/domain/backup_rules.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/data/document_picker_linux.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';

import '../database/support/test_db.dart';
import '../support/fake_document_picker.dart';
import 'support/rebuild.dart' show Row;

const _cover = 'aa/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _coverBytes = [0xff, 0xd8, 0xff, 7, 7, 7, 7, 7];
const _now = 1000000;

const Row _source = {'uid': 's1', 'kind': 'local', 'name': 'Music'};

Row _track([Row more = const {}]) => {
  'uid': 't1',
  'source': 's1',
  'locator': 'a.mp3',
  'rel_path': 'a.mp3',
  'title': 'A',
  'title_sort': '',
  'language_detected': 0,
  'added_at': 1,
  'status': 'present',
  ...more,
};

Row _playlist([Row more = const {}]) => {
  'uid': 'p1',
  'name': 'Road',
  'description': '',
  'created_at': 1,
  'updated_at': 1,
  ...more,
};

Row _entry(String uid, [Row more = const {}]) => {
  'uid': uid,
  'playlist': 'p1',
  'track': 't1',
  'sort_key': 'a0',
  'added_at': 1,
  'updated_at': 1,
  ...more,
};

Row _play(String uid, [Row more = const {}]) => {
  'uid': uid,
  'track': 't1',
  'played_at': 5,
  'skipped': 0,
  ...more,
};

Row _excluded(String uid, String folder) => {
  'uid': uid,
  'source': 's1',
  'folder_key': folder,
  'display_path': 'x',
  'added_at': 1,
  'updated_at': 1,
};

String _ndjson(List<Object> lines) =>
    [for (final line in lines) '${line is String ? line : jsonEncode(line)}\n']
        .join();

/// A ZIP holding [entries] in order; the images are stored, as the writer does.
List<int> _zip(Map<String, List<int>> entries, {Set<String> links = const {}}) {
  final out = OutputMemoryStream();
  final encoder = ZipEncoder()..startEncode(out);
  for (final MapEntry(key: name, value: bytes) in entries.entries) {
    final file = name.startsWith('covers/')
        ? ArchiveFile.noCompress(name, bytes.length, bytes)
        : ArchiveFile.bytes(name, bytes);
    if (links.contains(name)) file.mode = 0xa1ff;
    encoder.add(file);
  }
  encoder.endEncode();
  return out.getBytes();
}

/// The entries of a backup: a source and a song, then [parts]. The counts of
/// the manifest are those of the lines.
Map<String, List<int>> _entries(
  Map<BackupPart, List<Object>> parts, {
  Row manifest = const {},
}) {
  final all = <BackupPart, List<Object>>{
    BackupPart.sources: [_source],
    BackupPart.tracks: [_track()],
    ...parts,
  };
  return {
    for (final MapEntry(:key, :value) in all.entries)
      '${key.folder}/0001.ndjson': utf8.encode(_ndjson(value)),
    'covers/$_cover.jpg': _coverBytes,
    backupManifestName: utf8.encode(
      jsonEncode({
        'format': backupFormatName,
        'formatVersion': 1,
        'choices': ['playlists'],
        'counts': {
          for (final MapEntry(:key, :value) in all.entries)
            key.folder: value.length,
        },
        ...manifest,
      }),
    ),
  };
}

void main() {
  late Directory dir;
  late Directory cache;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('backup_read_test');
    cache = Directory('${dir.path}/cache')..createSync();
  });
  tearDown(() => dir.delete(recursive: true));

  File write(List<int> bytes) =>
      File('${dir.path}/in.zip')..writeAsBytesSync(bytes);

  BackupFileReader reader(
    List<int> bytes, {
    BackupLimits limits = const BackupLimits(),
    void Function(Isolate)? onSpawn,
  }) => BackupFileReader(
    write(bytes),
    limits: limits,
    now: DateTime.fromMillisecondsSinceEpoch(_now),
    onSpawn: onSpawn,
  );

  Future<Map<BackupPart, List<Row>>> lines(BackupFileReader reader) async {
    final out = <BackupPart, List<Row>>{};
    await for (final batch in reader.batches()) {
      final rows = (jsonDecode(batch.json) as List<Object?>).cast<Row>();
      expect(rows, hasLength(batch.rows));
      (out[batch.part] ??= []).addAll(rows);
    }
    return out;
  }

  Future<Map<BackupPart, List<Row>>> read(
    Map<BackupPart, List<Object>> parts,
  ) => lines(reader(_zip(_entries(parts))));

  Matcher tooLarge(BackupLimit limit) =>
      throwsA(isA<BackupTooLarge>().having((e) => e.limit, 'limit', limit));

  Future<void> rejects(List<int> bytes, Matcher error) async {
    await expectLater(reader(bytes).inspect(), error);
    await expectLater(lines(reader(bytes)), error);
  }

  group('rules', () {
    test('every exported column has a rule', () {
      for (final MapEntry(key: table, value: declared)
          in backupTables.entries) {
        for (final MapEntry(key: part, value: columns)
            in declared.columns.entries) {
          for (final column in columns) {
            final field = backupFieldName(table, column);
            expect(
              backupFields[part],
              contains(field),
              reason:
                  '${part.folder}.$field: add its rule to '
                  'lib/src/backup/domain/backup_rules.dart',
            );
          }
        }
      }
      expect(backupFields.keys, unorderedEquals(BackupPart.values));
    });

    test('a NOT NULL column is required', () async {
      final db = openTestDb();
      addTearDown(db.close);
      // Their lines have several shapes, and are not inserted as they are.
      const shaped = {BackupPart.aiGuides, BackupPart.installed};
      for (final MapEntry(key: table, value: declared)
          in backupTables.entries) {
        final notNull = {
          for (final row
              in await db.customSelect('PRAGMA table_info("$table")').get())
            if (row.read<int>('notnull') == 1) row.read<String>('name'),
        };
        for (final MapEntry(key: part, value: columns)
            in declared.columns.entries) {
          if (shaped.contains(part)) continue;
          for (final column in columns.where(notNull.contains)) {
            final field = backupFieldName(table, column);
            // A list table has no line for a song without names.
            if (backupListTables.contains(table)) continue;
            expect(
              backupFields[part]![field]!.required,
              isTrue,
              reason: '${part.folder}.$field',
            );
          }
        }
      }
    });

    test('a line that breaks a rule is left out and counted', () async {
      final bad = <Object>[
        'not json',
        '[1]',
        _track({'uid': 't2', 'title': 5}),
        _track({'uid': ''}),
        _track({'uid': 'x' * 201}),
        _track({'uid': 'a\nb'}),
        _track({'uid': 't3', 'locator': 'x' * 70000}),
        _track({'uid': 't4', 'added_at': -1}),
        _track({'uid': 't5', 'status': 'gone'}),
        _track({'uid': 't6', 'status': 'missing'}),
        _track({'uid': 't7'}..['title'] = 'half \ud800'),
        jsonEncode(_track({'uid': 't8'}))
            .replaceFirst('}', ',"online":{"n":1e999}}'),
        _track({'uid': 't9'})..remove('locator'),
        _track({'uid': 't10', 'online': _nested(40)}),
      ];
      final file = _entries({
        BackupPart.tracks: [_track(), ...bad],
      });
      final summary = await reader(_zip(file)).inspect();

      expect(summary.dropped, bad.length);
      expect(summary.rows[BackupPart.tracks], 1);
      expect(summary.choices, {BackupChoice.playlists});
    });

    test('an amount out of range is left out, not its line', () async {
      const max = 1 << 40;
      const columns = [
        'size_bytes',
        'duration_ms',
        'track_no',
        'disc_no',
        'year',
        'track_total',
        'disc_total',
        'bitrate',
        'sample_rate',
        'bit_depth',
        'channels',
      ];
      Row all(int value) => {for (final column in columns) column: value};
      Row offset(String track, int value) => {
        'track': track,
        'lyrics_offset_ms': value,
      };
      final got = await read({
        BackupPart.tracks: [
          _track(all(max)),
          _track({'uid': 't2', ...all(max + 1)}),
          _track({'uid': 't3', ...all(-1)}),
        ],
        BackupPart.trackUser: [
          offset('t1', -max),
          offset('t2', max + 1),
          offset('t3', -max - 1),
        ],
        BackupPart.plays: [
          _play('a', {'listened_ms': max + 1}),
        ],
        BackupPart.lyricsPins: [
          {
            'track': 't1',
            'provider_id': 'p',
            'provider_name': 'P',
            'remote_id': 'r',
            'plain_text': 'la',
            'instrumental': 0,
            'remote_duration_ms': max + 1,
            'pinned_at': 1,
            'updated_at': 1,
          },
        ],
      });
      final tracks = got[BackupPart.tracks]!;
      expect(tracks, [
        _track(all(max)),
        _track({'uid': 't2'}),
        _track({'uid': 't3'}),
      ]);
      expect(got[BackupPart.trackUser]!.map((l) => l['lyrics_offset_ms']), [
        -max,
        0,
        0,
      ]);
      expect(got[BackupPart.plays]!.single, isNot(contains('listened_ms')));
      expect(
        got[BackupPart.lyricsPins]!.single,
        isNot(contains('remote_duration_ms')),
      );
    });

    test('a long tag or name costs neither the song nor the list', () async {
      final long = 'x' * 70000;
      final song = _track({
        for (final column in [
          'title',
          'artist',
          'album',
          'album_artist',
          'genre',
          'composer',
          'language',
          'title_sort',
          'artist_sort',
          'album_sort',
          'release_type',
          'mb_album_id',
          'codec',
        ])
          column: long,
        'artists': [long],
        'genres': List.filled(1001, 'g'),
      });
      final list = _playlist({'name': long, 'name_key': long});
      final source = {..._source, 'name': long};
      final got = await read({
        BackupPart.sources: [source],
        BackupPart.tracks: [song],
        BackupPart.playlists: [list],
      });
      expect(got[BackupPart.sources], [source]);
      expect(got[BackupPart.tracks], [song]);
      expect(got[BackupPart.playlists], [list]);
    });

    test('a line over the line limit is left out', () async {
      final bytes = _zip(
        _entries({
          BackupPart.tracks: [
            _track(),
            _track({'uid': 't2', 'comment': 'x' * 2000}),
          ],
        }),
      );
      final summary = await reader(
        bytes,
        limits: const BackupLimits(lineBytes: 1000),
      ).inspect();
      expect((summary.rows[BackupPart.tracks], summary.dropped), (1, 1));
    });

    test('unknown fields and parts are passed over', () async {
      final entries = _entries({
        BackupPart.tracks: [
          _track({
            'new_field': 1,
            'extra_tags': {'v': 9, 'releaseDate': 'd'},
          }),
        ],
      });
      entries['new_part/0001.ndjson'] = utf8.encode('{}\n');
      final got = await lines(reader(_zip(entries)));
      expect(got[BackupPart.tracks], [
        _track({
          'extra_tags': {'releaseDate': 'd'},
        }),
      ]);
    });

    test('a sort key of a wrong form is left out', () async {
      final got = await read({
        BackupPart.playlists: [_playlist()],
        BackupPart.playlistEntries: [
          _entry('ok'),
          _entry('trailing-zero', {'sort_key': 'a10'}),
          _entry('short', {'sort_key': 'b1'}),
          _entry('digit', {'sort_key': 'a!'}),
          _entry('empty', {'sort_key': ''}),
        ],
      });
      expect(got[BackupPart.playlistEntries]!.map((l) => l['uid']), ['ok']);
    });

    test('a sort key over 1000 characters is left out', () async {
      final got = await read({
        BackupPart.playlists: [_playlist()],
        BackupPart.playlistEntries: [
          _entry('ok', {'sort_key': 'a1${'1' * 998}'}),
          _entry('long', {'sort_key': 'a1${'1' * 999}'}),
        ],
      });
      expect(got[BackupPart.playlistEntries]!.map((l) => l['uid']), ['ok']);
    });

    test('an excluded folder that is the whole source is left out', () async {
      final got = await read({
        BackupPart.excludedFolders: [
          _excluded('ok', 'a/b'),
          _excluded('e', ''),
        ],
      });
      expect(got[BackupPart.excludedFolders]!.map((l) => l['uid']), ['ok']);
    });

    test('a folder key with a slash at an end is left out', () async {
      final got = await read({
        BackupPart.excludedFolders: [
          _excluded('ok', 'a'),
          _excluded('end', 'a/'),
          _excluded('start', '/a'),
        ],
        BackupPart.cloudFolders: [
          _excluded('all', ''),
          _excluded('cloud-end', 'a/'),
        ],
      });
      expect(got[BackupPart.excludedFolders]!.map((l) => l['uid']), ['ok']);
      expect(got[BackupPart.cloudFolders]!.map((l) => l['uid']), ['all']);
    });

    test('a time ahead of this device becomes now, the line stays', () async {
      const nextWeek = _now + 7 * 86400000;
      final got = await read({
        BackupPart.playlists: [
          _playlist({'created_at': nextWeek}),
        ],
        BackupPart.playlistEntries: [_entry('e1'), _entry('e2')],
      });
      expect(got[BackupPart.playlists]!.single['created_at'], _now);
      expect(got[BackupPart.playlistEntries], hasLength(2));
    });

    test('a setting outside the exported keys is left out', () async {
      final got = await read({
        BackupPart.settings: [
          {'key': 'app.theme', 'value': 'dark'},
          {'key': 'ai.default_permission', 'value': 'full'},
          {'key': 'ai.prompts', 'value': <Object>[]},
        ],
        BackupPart.aiGuides: [
          {'key': 'ai.prompts', 'value': <Object>[]},
          {'key': 'ai.default_permission', 'value': 'full'},
          {'name': 'half a skill'},
        ],
      });
      expect(got[BackupPart.settings]!.map((l) => l['key']), ['app.theme']);
      expect(got[BackupPart.aiGuides]!.map((l) => l['key']), ['ai.prompts']);
    });

    test('a child of a parent that is not in the file is left out', () async {
      final entries = _entries({
        BackupPart.playlists: [
          _playlist({'origin_source': 'nowhere'}),
        ],
        BackupPart.playlistEntries: [
          _entry('ok'),
          _entry('no-list', {'playlist': 'nowhere'}),
          _entry('no-song', {'track': 'nowhere'}),
        ],
        BackupPart.tracks: [
          _track(),
          _track({'uid': 't2', 'source': 'nowhere'}),
        ],
        BackupPart.plays: [
          _play('pl'),
          _play('orphan', {'track': 't2'}),
        ],
        BackupPart.customCovers: [
          for (final (key, cover) in [
            ('k1', _cover),
            ('k2', 'bb/${'b' * 32}'),
            ('k3', '../x'),
          ])
            {
              'kind': 'artist',
              'item_key': key,
              'cover_key': cover,
              'updated_at': 1,
            },
        ],
      });
      final got = await lines(reader(_zip(entries)));

      expect(
        got[BackupPart.playlists]!.single,
        isNot(contains('origin_source')),
      );
      expect(got[BackupPart.playlistEntries]!.map((l) => l['uid']), ['ok']);
      expect(got[BackupPart.plays]!.map((l) => l['uid']), ['pl']);
      expect(got[BackupPart.customCovers]!.map((l) => l['item_key']), ['k1']);
      expect((await reader(_zip(entries)).inspect()).dropped, 6);
    });

    for (final number in const [0, 57]) {
      group('break $number:', () {
        setUp(() => undoBreak = number);
        tearDown(() => undoBreak = 0);
        test('a date past what DateTime holds is no date', () async {
          const last = 8640000000000000;
          Future<int?> created(int at) async => (await reader(
            _zip(_entries({}, manifest: {'createdAt': at})),
          ).inspect()).createdAt;
          expect(await created(last), last);
          expect(await created(last + 1), isNull);
        });
      });
    }

    test('the summary counts the songs of Favorites', () async {
      final bytes = _zip(
        _entries({
          BackupPart.playlists: [
            _playlist(),
            _playlist({'uid': 'favorites', 'kind': 'favorites'}),
          ],
          BackupPart.playlistEntries: [
            _entry('other'),
            _entry('liked', {'playlist': 'favorites'}),
            _entry('broken', {'playlist': 'favorites', 'track': 'nowhere'}),
          ],
        }),
      );
      expect((await reader(bytes).inspect()).favorites, 1);
    });

    test('parents come before children and plays come last', () async {
      final got = await read({
        BackupPart.plays: [_play('a')],
        BackupPart.trackTranslationPrefs: [
          {'track': 't1', 'updated_at': 1},
        ],
        BackupPart.playlists: [_playlist()],
        BackupPart.libraryTracks: [
          {'track': 't1', 'added_at': 1},
        ],
      });
      expect(got.keys, [
        BackupPart.sources,
        BackupPart.tracks,
        BackupPart.libraryTracks,
        BackupPart.playlists,
        BackupPart.trackTranslationPrefs,
        BackupPart.plays,
      ]);
    });
  });

  group('the whole file', () {
    final good = _entries({});

    test('chunks of a part are read in the order of their number', () async {
      final entries = _entries({
        BackupPart.plays: [_play('a'), _play('b')],
      });
      // The later chunk comes first in the ZIP.
      entries.remove('plays/0001.ndjson');
      entries['plays/0002.ndjson'] = utf8.encode(_ndjson([_play('b')]));
      entries['plays/0001.ndjson'] = utf8.encode(_ndjson([_play('a')]));
      final got = await lines(reader(_zip(entries)));
      expect(got[BackupPart.plays]!.map((l) => l['uid']), ['a', 'b']);
    });

    // Every entry is under its own limit; together they are not.
    test('unpacked sizes add up against the total limit', () async {
      final bytes = _zip(
        _entries({
          BackupPart.plays: [for (var i = 0; i < 20; i++) _play('$i')],
          BackupPart.playlists: [
            _playlist({'description': 'x' * 1500}),
          ],
        }),
      );
      await expectLater(
        reader(
          bytes,
          limits: const BackupLimits(entryBytes: 2000, totalBytes: 2500),
        ).inspect(),
        tooLarge(BackupLimit.totalBytes),
      );
    });

    test('each size limit is held', () async {
      final bytes = _zip(good);
      for (final (limits, limit) in const [
        (BackupLimits(fileBytes: 100), BackupLimit.fileBytes),
        (BackupLimits(entries: 2), BackupLimit.entries),
        (BackupLimits(entryBytes: 50), BackupLimit.entryBytes),
        (BackupLimits(rows: 1), BackupLimit.rows),
      ]) {
        await expectLater(
          reader(bytes, limits: limits).inspect(),
          tooLarge(limit),
        );
      }
    });

    test('a name that leaves the folder', () async {
      await rejects(
        _zip({
          ...good,
          '../evil': [1],
        }),
        throwsA(isA<BackupDamaged>()),
      );
    });

    test('two entries of one name', () async {
      await rejects(
        _zip({
          ...good,
          'note.txt': [1],
          'NOTE.txt': [2],
        }),
        throwsA(isA<BackupDamaged>()),
      );
    });

    test('a symlink', () async {
      await rejects(
        _zip(
          {
            ...good,
            'link': [1],
          },
          links: {'link'},
        ),
        throwsA(isA<BackupDamaged>()),
      );
    });

    test('one changed byte', () async {
      final bytes = _zip(good);
      final at = _indexOf(bytes, _coverBytes);
      bytes[at + 5] ^= 1;
      await rejects(bytes, throwsA(isA<BackupDamaged>()));
    });

    test('data longer than its entry declares is damage', () async {
      final bytes = _zip(good);
      // The last place the name stands is its central record, whose unpacked
      // size is 22 bytes ahead of the end of the fixed part.
      final name = utf8.encode('tracks/0001.ndjson');
      final record = _lastIndexOf(bytes, name) - 46;
      bytes.setRange(record + 24, record + 28, [1, 0, 0, 0]);
      await rejects(bytes, throwsA(isA<BackupDamaged>()));
    });

    test('a lost chunk', () async {
      final entries = _entries({
        BackupPart.plays: [_play('a'), _play('b')],
      });
      entries['plays/0001.ndjson'] = utf8.encode(_ndjson([_play('a')]));
      await rejects(_zip(entries), throwsA(isA<BackupDamaged>()));
    });

    test('a file of a newer version', () async {
      await rejects(
        _zip(_entries({}, manifest: {'formatVersion': 2})),
        throwsA(isA<BackupNewerVersion>()),
      );
    });

    test('not a backup', () async {
      final notBackup = throwsA(isA<BackupNotBackup>());
      await rejects(
        utf8.encode('just some text, long enough to look at'),
        notBackup,
      );
      await rejects(
        _zip({
          'a.txt': [1],
        }),
        notBackup,
      );
      await rejects(
        _zip({
          'note.txt': [1],
          'NOTE.txt': [2],
        }),
        notBackup,
      );
      await rejects(_zip(_entries({}, manifest: {'format': 'x'})), notBackup);
    });

    test('a cut off file', () async {
      final bytes = _zip(good);
      await rejects(
        bytes.sublist(0, bytes.length - 10),
        throwsA(isA<BackupDamaged>()),
      );
    });

    test('a copy that is gone says nothing about the file', () async {
      await expectLater(
        BackupFileReader(File('${dir.path}/gone.zip')).inspect(),
        throwsA(isA<BackupUnreadable>()),
      );
    });

    test('errors hold nothing from the file', () async {
      for (final entries in [
        {
          ...good,
          '../SECRET-NAME': <int>[1],
        },
        {...good, backupManifestName: utf8.encode('SECRET-TEXT')},
      ]) {
        await expectLater(
          reader(_zip(entries)).inspect(),
          throwsA(
            predicate((e) => e is BackupException && !'$e'.contains('SECRET')),
          ),
        );
      }
    });
  });

  group('batches', () {
    test('stay under the byte limit and the line limit', () async {
      // One chunk holds all of it here; the writer would cut it.
      const limits = BackupLimits(entryBytes: 64 << 20);
      final bytes = _zip(
        _entries({
          BackupPart.tracks: [
            _track(),
            // About 12 MB in all, one line close to the limit of a batch.
            for (var i = 0; i < 300; i++)
              _track({'uid': 'l$i', 'comment': 'é' * 15000}),
            _track({'uid': 'huge', 'comment': 'x' * (limits.lineBytes - 500)}),
            for (var i = 0; i < 1200; i++) _track({'uid': 's$i'}),
          ],
        }),
      );
      var rows = 0;
      await for (final batch in reader(bytes, limits: limits).batches()) {
        expect(
          utf8.encode(batch.json).length,
          lessThanOrEqualTo(limits.batchBytes),
        );
        expect(batch.rows, lessThanOrEqualTo(limits.batchRows));
        if (batch.part == BackupPart.tracks) rows += batch.rows;
      }
      expect(rows, 1502);
    });

    test('a reader killed between batches ends in an error', () async {
      Isolate? isolate;
      final batches = StreamIterator<BackupBatch>(
        reader(
          _zip(_entries({})),
          limits: const BackupLimits(batchRows: 1),
          onSpawn: (spawned) => isolate = spawned,
        ).batches(),
      );
      expect(await batches.moveNext(), isTrue);
      isolate!.kill(priority: Isolate.immediate);

      await expectLater(
        batches.moveNext().timeout(const Duration(seconds: 10)),
        throwsA(isA<BackupUnreadable>()),
      );
    });
  });

  group('the copy', () {
    const doc = PickedDocument(name: 'b.zip', handle: 'doc');
    Directory folder() => Directory('${cache.path}/backup-import');

    test('is made outside the folder an export empties', () async {
      final picker = FakeDocumentPicker.inMemory()..put('doc', 'data');
      final copy = await copyBackup(picker, doc, cache);
      expect(copy.parent.path, folder().path);
      expect(copy.readAsStringSync(), 'data');
      expect(picker.lastMaxBytes, const BackupLimits().fileBytes);
    });

    test('has a name no earlier copy had', () async {
      final picker = FakeDocumentPicker.inMemory()..put('doc', 'data');
      final first = await copyBackup(picker, doc, cache);
      final second = await copyBackup(picker, doc, cache);
      expect(second.path, isNot(first.path));
    });

    test('a document over the cap is too large and leaves no copy', () async {
      final source = File('${dir.path}/big')
        ..writeAsBytesSync(List.filled(11, 1));
      final big = PickedDocument(name: 'b.zip', handle: source.path);
      await expectLater(
        copyBackup(
          LinuxDocumentPicker(),
          big,
          cache,
          limits: const BackupLimits(fileBytes: 10),
        ),
        tooLarge(BackupLimit.fileBytes),
      );
      expect(folder().listSync(), isEmpty);

      final fits = await copyBackup(
        LinuxDocumentPicker(),
        big,
        cache,
        limits: const BackupLimits(fileBytes: 11),
      );
      expect(fits.lengthSync(), 11);
    });

    test('is removed after a failure and by the next pick', () async {
      folder().createSync(recursive: true);
      final leftover = File('${folder().path}/old')..writeAsStringSync('x');
      await copyBackup(
        FakeDocumentPicker.inMemory()..put('doc', 'd'),
        doc,
        cache,
      );
      expect(leftover.existsSync(), isFalse);

      final failing = FakeDocumentPicker()
        ..onReadFile = (doc, target, max) async {
          target.writeAsStringSync('half');
          return const Err(DocumentError.unreadable);
        };
      await expectLater(
        copyBackup(failing, doc, cache),
        throwsA(isA<BackupUnreadable>()),
      );
      expect(folder().listSync(), isEmpty);

      final copy = await copyBackup(
        FakeDocumentPicker.inMemory()..put('doc', 'd'),
        doc,
        cache,
      );
      await deleteBackupCopy(copy);
      expect(folder().listSync(), isEmpty);
    });

    test('an earlier copy that fails late leaves the newer one', () async {
      final held = Completer<void>();
      final slow = FakeDocumentPicker()
        ..onReadFile = (doc, target, max) async {
          await held.future;
          return const Err(DocumentError.unreadable);
        };
      final earlier = expectLater(
        copyBackup(slow, doc, cache),
        throwsA(isA<BackupUnreadable>()),
      );
      final newer = await copyBackup(
        FakeDocumentPicker.inMemory()..put('doc', 'd'),
        doc,
        cache,
      );
      held.complete();
      await earlier;
      expect(newer.existsSync(), isTrue);
    });

    test('left by a closed app is removed, a newer one is not', () async {
      final picker = FakeDocumentPicker.inMemory()..put('doc', 'data');
      final left = await copyBackup(picker, doc, cache);
      final stamp = int.parse(left.uri.pathSegments.last.split('.').first);
      await deleteBackupCopies(cache, before: stamp);
      expect(left.existsSync(), isTrue);
      await deleteBackupCopies(cache, before: stamp + 1);
      expect(left.existsSync(), isFalse);
    });

    test('a full storage does not blame the file', () async {
      final full = FakeDocumentPicker()
        ..onReadFile = (doc, target, max) async =>
            const Err(DocumentError.noSpace);
      await expectLater(
        copyBackup(full, doc, cache),
        throwsA(isA<BackupUnreadable>()),
      );
    });
  });
}

int _lastIndexOf(List<int> bytes, List<int> part) {
  var at = _indexOf(bytes, part);
  while (true) {
    try {
      at += 1 + _indexOf(bytes.sublist(at + 1), part);
    } on StateError {
      return at;
    }
  }
}

Object _nested(int depth) => depth == 0 ? 1 : {'a': _nested(depth - 1)};

int _indexOf(List<int> bytes, List<int> part) {
  for (var i = 0; i + part.length <= bytes.length; i++) {
    var same = true;
    for (var j = 0; same && j < part.length; j++) {
      same = bytes[i + j] == part[j];
    }
    if (same) return i;
  }
  throw StateError('not found');
}
