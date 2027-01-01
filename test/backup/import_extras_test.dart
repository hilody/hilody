import 'package:hilody/src/foundation/undo_break.dart';

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/ai_settings_store.dart';
import 'package:hilody/src/ai/data/skill_store.dart';
import 'package:hilody/src/backup/data/backup_exporter.dart';
import 'package:hilody/src/backup/data/backup_file_reader.dart';
import 'package:hilody/src/backup/data/import/import_extras.dart';
import 'package:hilody/src/backup/domain/backup_extras.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/domain/backup_guides.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/database.dart'
    show customCoverKey, setCustomCover;
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/fonts/domain/builtin_fonts.dart';
import 'package:hilody/src/fonts/data/startup_font.dart';
import 'package:hilody/src/library/data/custom_cover_store.dart';
import 'package:hilody/src/library/domain/custom_cover_controller.dart';
import 'package:hilody/src/library/state/cloud/cloud_settings.dart';
import 'package:hilody/src/library/data/scan/native_cover_import.dart';
import 'package:hilody/src/library/domain/covers/cover_choice.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/library/state/scan/scan_settings.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/library/domain/scan/native_failure.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/listen_recorder_provider.dart';
import 'package:logging/logging.dart';

import '../database/support/test_db.dart';
import '../support/memory_settings_store.dart';
import '../support/test_app_paths.dart';
import 'support/import_lines.dart';
import 'support/rebuild.dart' show Row;
import 'support/settings_samples.dart';

/// No native call: a file that starts with `G` is a picture.
class _Importer implements CoverImporter {
  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    CoverCrop? crop,
  }) async {
    final bytes = File(path).readAsBytesSync();
    if (bytes.first == 0x49) throw StateError('disk');
    if (bytes.first != 0x47) {
      return const CoverImportResult.failed(
        NativeFailure(kind: 'unsupported', transient: false),
      );
    }
    return CoverImportResult.done(
      key: 'cd/${bytes.last.toRadixString(16).padLeft(32, '0')}',
    );
  }
}

const _good = [0x47, 1];
const _notAPicture = [0x58, 2];
const _breaks = [0x49, 3];

String _key(int n) => 'ab/${'$n'.padLeft(32, '0')}';

Row _cover(String kind, String itemKey, int picture) => {
  'kind': kind,
  'item_key': itemKey,
  'cover_key': _key(picture),
  'updated_at': 1,
};

Row _setting(String key, Object? value) => {'key': key, 'value': value};

Row _skill(String name, String instructions, [Row more = const {}]) => {
  'name': name,
  'description': '',
  'instructions': instructions,
  'show_in_slash': 1,
  'created_at': 1,
  'updated_at': 1,
  ...more,
};

/// The user picks [choose] between the read of the file and its write.
class _ChosenMeanwhile implements CustomCoverController {
  _ChosenMeanwhile(this.covers, this.choose);

  final CustomCoverController covers;
  final Future<void> Function() choose;

  @override
  Future<CoverChange> changeCover(
    CustomCoverKind kind,
    String itemKey,
    CoverChoice choice,
  ) async {
    await choose();
    return covers.changeCover(kind, itemKey, choice);
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // The tests once per break, so that no break hides another: group `break 0`
  // is the control and must stay green.
  for (final number in const [
    0,
    12,
    13,
    15,
    16,
    161,
    17,
    18,
    181,
    191,
    20,
    21,
    211,
    22,
    30,
    31,
    32,
    33,
    34,
    40,
    41,
    43,
    44,
    45,
    46,
    47,
    48,
    49,
    50,
    51,
    55,
    56,
    57,
    60,
    61,
    70,
    71,
    72,
    73,
    74,
  ]) {
    group('break $number:', () {
      setUp(() => undoBreak = number);
      tearDown(() => undoBreak = 0);
      _tests();
    });
  }
}

void _tests() {
  late AppDatabase db;
  late Directory root;
  late MemorySettingsStore store;
  late SkillStore skills;
  late CustomCoverStore covers;
  late int rescans;

  setUp(() {
    db = openTestDb();
    root = Directory.systemTemp.createTempSync('import_extras');
    store = MemorySettingsStore();
    skills = SkillStore(db);
    covers = CustomCoverStore(
      db,
      Directory('${root.path}/data'),
      importer: _Importer(),
      previewDir: Directory('${root.path}/preview'),
    );
    rescans = 0;
  });
  tearDown(() async {
    skills.dispose();
    await db.close();
    root.deleteSync(recursive: true);
  });

  File file(
    Map<BackupPart, List<Row>> parts, {
    Map<String, List<int>> pictures = const {},
    int dropped = 0,
  }) => backupOf(
    File('${root.path}/in.zip'),
    parts,
    pictures: pictures,
    dropped: dropped,
  );

  Future<BackupExtras> extras(
    File from, {
    bool useSettings = true,
    bool useGuides = false,
    CustomCoverController? controller,
    int maxHeld = 16 << 20,
  }) async {
    final reader = BackupFileReader(from);
    final summary = await reader.inspect();
    return importExtras(
      db,
      reader,
      summary: summary,
      settings: store,
      useSettings: useSettings,
      guides: useGuides ? BackupGuides.from(summary.guideLines) : null,
      covers: controller ?? covers,
      maxHeld: maxHeld,
      skills: skills,
      tempDir: Directory('${root.path}/cache'),
      rescan: () => rescans++,
    );
  }

  Future<int> count(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
          .read<int>('n');

  Future<void> addPlaylist(String uid) => db.customStatement(
    'INSERT INTO playlists (uid, name, created_at, updated_at) '
    'VALUES (?, ?, 1, 1)',
    [uid, uid],
  );

  group('settings', () {
    test('every exported setting comes back from an export', () async {
      final samples = settingSamples();
      final from = MemorySettingsStore();
      for (final MapEntry(:key, :value) in samples.entries) {
        await from.write(key, value.stored);
      }
      final target = File('${root.path}/out.zip');
      await exportBackup(
        db,
        target,
        choices: {BackupChoice.settings},
        appVersion: '1',
        settings: from,
      );
      await extras(target);
      for (final key in samples.keys) {
        final expected = switch (key) {
          // Lines of the guides, and what the user picks again: it says who
          // gets lyrics.
          'ai.instructions' ||
          'ai.prompts' ||
          'lyrics.reading.ai_plugin' ||
          'lyrics.reading.source' ||
          'lyrics.translation.on' ||
          'lyrics.translation.service' => null,
          'online.sources' => {
            'pins': ['plugin-a'],
          },
          _ => samples[key]!.stored,
        };
        expect(store.read(key), expected, reason: key);
      }
    });

    test('importing twice changes nothing the second time', () async {
      final from = file({
        BackupPart.settings: [
          _setting('app.text_scale', 125),
          _setting('online.sources', {
            'pins': ['b'],
          }),
        ],
      });
      expect((await extras(from)).settings, 2);
      expect((await extras(from)).settings, 0);
    });

    test('the box off writes nothing and says so', () async {
      final done = await extras(
        file({
          BackupPart.settings: [_setting('app.text_scale', 125)],
        }),
        useSettings: false,
      );
      expect(store.read('app.text_scale'), isNull);
      expect(done.settings, 0);
      expect(done.leftOut, isTrue);
    });

    test('pins are added and the use of sources stays', () async {
      await store.write('online.sources', {
        'used': {'a': 5},
        'pins': ['a'],
      });
      await extras(
        file({
          BackupPart.settings: [
            _setting('online.sources', {
              'used': {'z': 1},
              'pins': ['b', 'a'],
            }),
          ],
        }),
      );
      expect(store.read('online.sources'), {
        'used': {'a': 5},
        'pins': ['a', 'b'],
      });
    });

    test('no permission and no reading plugin is taken', () async {
      await store.write('lyrics.reading.ai_plugin', {
        'id': 'mine',
        'installedAt': 1,
      });
      final done = await extras(
        file({
          BackupPart.settings: [
            _setting('ai.default_permission', 'auto'),
            _setting('lyrics.reading.ai_plugin', {'id': 'theirs'}),
          ],
          // The permission is no line the reader takes.
        }, dropped: 1),
      );
      expect(store.read('ai.default_permission'), isNull);
      expect(store.read('lyrics.reading.ai_plugin'), {
        'id': 'mine',
        'installedAt': 1,
      });
      expect(done.toAdd.readingPlugin.first, ['theirs']);
    });

    test('a file never chooses who gets lyrics, nor starts sending', () async {
      await store.write('lyrics.translation.service', 'mine');
      await store.write('lyrics.translation.on', false);
      await store.write('lyrics.reading.source', 'auto');
      await store.write('lyrics.auto_search', false);
      final done = await extras(
        file({
          BackupPart.installed: [
            {'type': 'plugin', 'install_id': 'theirs', 'name': 'Their plugin'},
          ],
          BackupPart.settings: [
            _setting('lyrics.translation.service', 'theirs'),
            _setting('lyrics.translation.on', true),
            _setting('lyrics.reading.source', 'aiPlugin'),
            // Of the wrong type: it would read as on.
            _setting('lyrics.auto_search', 'x'),
          ],
        }),
      );
      expect(store.read('lyrics.translation.service'), 'mine');
      expect(store.read('lyrics.translation.on'), false);
      expect(store.read('lyrics.reading.source'), 'auto');
      expect(store.read('lyrics.auto_search'), false);
      expect(done.settings, 0);
      expect(done.toAdd.translationService.first, ['Their plugin']);
      expect(done.leftOut, isTrue);
    });

    for (final (key, off, on) in const <(String, Object, Object)>[
      ('lyrics.auto_search', false, true),
      ('lyrics.reading.enabled', false, true),
      ('lyrics.reading.ja_style', 'off', 'romajiOnly'),
      ('lyrics.reading.zh_style', 'off', 'pinyinUnder'),
      ('lyrics.reading.ko_style', 'off', 'romaja'),
    ]) {
      test('$key that is off here stays off', () async {
        final from = file({
          BackupPart.settings: [_setting(key, on)],
        });
        await store.write(key, off);
        final done = await extras(from);
        expect(store.read(key), off);
        expect((done.settings, done.invalid), (0, 0));
        expect(done.leftOut, isTrue);

        // Not off here: the file's value is taken.
        await store.write(key, null);
        expect((await extras(from)).settings, 1);
        expect(store.read(key), on);
      });
    }

    test('a file may switch a send off', () async {
      final done = await extras(
        file({
          BackupPart.settings: [_setting('lyrics.auto_search', false)],
        }),
      );
      expect(store.read('lyrics.auto_search'), false);
      expect(done.leftOut, isFalse);
    });

    test('a value too large is left out and counted', () async {
      final from = file({
        BackupPart.settings: [_setting('app.font', 'x' * (300 * 1024))],
        BackupPart.aiGuides: [_setting('ai.instructions', 'x' * (300 * 1024))],
      });
      final reader = BackupFileReader(from);
      final summary = await reader.inspect();
      expect(summary.dropped, 2);
      expect(summary.guideLines, isEmpty);
      await extras(from);
      expect(store.read('app.font'), isNull);
    });

    test('all values together are capped', () async {
      final keys = settingSamples().keys
          .where((k) => k.startsWith('appearance.') || k.startsWith('app.'))
          .take(9)
          .toList();
      expect(keys, hasLength(9));
      final from = file({
        BackupPart.settings: [
          for (final key in keys) _setting(key, 'x' * (250 * 1024)),
        ],
      });
      expect((await extras(from)).settings, 8);
      expect((await BackupFileReader(from).inspect()).dropped, 1);
    });

    test('one scan when what a scan reads changed', () async {
      await extras(
        file({
          BackupPart.settings: [
            _setting('library.min_duration_ms', 60000),
            _setting('library.min_size_bytes', 200000),
          ],
        }),
      );
      expect(rescans, 1);
      await extras(
        file({
          BackupPart.settings: [_setting('app.text_scale', 125)],
        }),
      );
      expect(rescans, 1);
    });
  });

  test('guides and covers come back from an export', () async {
    final other = openTestDb();
    addTearDown(other.close);
    final otherSkills = SkillStore(other);
    addTearDown(otherSkills.dispose);
    final from = MemorySettingsStore();
    await from.write('ai.instructions', 'Be brief');
    await from.write('ai.prompts', [
      {
        'label': 'Night',
        'body': 'Ten songs',
        'enabled': false,
        'edited': false,
      },
    ]);
    await otherSkills.insert((
      name: 'Tidy',
      description: 'Playlists',
      instructions: 'Find doubles',
      tools: ['queue'],
    ), showInSlash: false);
    await other.customStatement(
      'INSERT INTO playlists (uid, name, created_at, updated_at) '
      "VALUES ('p1', 'p1', 1, 1)",
    );
    await setCustomCover(other, 'playlist', 'p1', _key(1), now: 1);
    final images = Directory('${root.path}/theirs');
    File('${images.path}/covers/full/${_key(1)}.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_good);
    final target = File('${root.path}/out.zip');
    await exportBackup(
      other,
      target,
      choices: {BackupChoice.edits, BackupChoice.settings},
      appVersion: '1',
      settings: from,
      customCovers: images,
    );

    await addPlaylist('p1');
    await extras(target, useGuides: true);

    expect(store.read('ai.instructions'), from.read('ai.instructions'));
    expect(store.read('ai.prompts'), from.read('ai.prompts'));
    final skill = (await skills.all()).single;
    expect(
      (skill.name, skill.description, skill.instructions, skill.showInSlash),
      ('Tidy', 'Playlists', 'Find doubles', false),
    );
    expect(skill.tools, ['queue']);
    expect(await customCoverKey(db, 'playlist', 'p1'), isNotNull);
  });

  group('a value of the wrong type', () {
    const wrong = <Object>[
      7,
      -1e300,
      true,
      'secret words',
      [1, 'a'],
      {'a': 1},
    ];

    test('makes none of the direct readers throw', () async {
      const keys = [
        'app.font',
        'cloud.fullRescanInterval',
        'cloud.useMeteredData',
        'library.artist_separators',
        'library.artist_keep_whole',
        'library.genre_separators',
        'library.genre_keep_whole',
        'library.language_source',
        'playback.listen_rule',
      ];
      // Readers that keep a provider, each time on a fresh one.
      Future<void> read(String reason) async {
        final container = ProviderContainer(
          overrides: [settingsStoreProvider.overrideWithValue(store)],
        );
        addTearDown(container.dispose);
        for (final reader in <void Function()>[
          () => container.read(minDurationMsProvider),
          () => container.read(currentReadRulesProvider),
          () => container.read(cloudUseMeteredDataProvider),
          () => container.read(cloudFullRescanIntervalProvider),
          () => readListenRule(store),
        ]) {
          expect(reader, returnsNormally, reason: reason);
        }
        expect(
          await prepareStartupFont(
            paths: TestAppPaths.under(root),
            settings: store,
            registrar: FontRegistrar(),
          ),
          defaultFontId,
          reason: reason,
        );
      }

      for (final raw in wrong) {
        for (final key in keys) {
          await store.write(key, raw);
        }
        // The older key is read only while the newer one is not there.
        await store.write('library.min_duration_ms', null);
        await store.write('library.skip_short_tracks', raw);
        await read('older key = $raw');
        await store.write('library.min_duration_ms', raw);
        await read('$raw');
      }
    });

    test('is not put in the log', () async {
      await store.write('ai.prompts', 'secret words');
      final logged = <String>[];
      final sub = Logger.root.onRecord.listen(
        (r) => logged.add('${r.message} ${r.error ?? ''}'),
      );
      addTearDown(sub.cancel);
      settingSamples()['ai.prompts']!.read!(store);
      expect(logged.join(), contains('ai.prompts'));
      expect(logged.join(), isNot(contains('secret words')));
    });
  });

  group('guides', () {
    File guides() => file({
      BackupPart.aiGuides: [
        _setting('ai.instructions', 'Be\u202E brief'),
        _setting('ai.prompts', [
          {'label': 'Night\u202E', 'body': 'Ten songs', 'permission': 'auto'},
          {'key': 'not-a-builtin'},
        ]),
        _skill('Tidy\u200B', 'Find doubles', {'tools_json': '["queue"]'}),
        _skill('Bad', 'Do {{input}}'),
      ],
    });

    test('nothing is written with the box off', () async {
      final done = await extras(guides());
      expect(store.read('ai.instructions'), isNull);
      expect(store.read('ai.prompts'), isNull);
      expect(await skills.all(), isEmpty);
      expect(done.guides, 0);
      expect(done.leftOut, isTrue);
    });

    test('what is written is cleaned and checked', () async {
      final done = await extras(guides(), useGuides: true);
      expect(store.read('ai.instructions'), 'Be brief');
      expect(store.read('ai.prompts'), [
        {
          'label': 'Night',
          'body': 'Ten songs',
          'enabled': true,
          'edited': false,
        },
      ]);
      expect((await skills.all()).map((s) => s.name), ['Tidy']);
      expect(done.guides, 3);
      // The unknown builtin and the skill with a variable.
      expect(done.invalid, 2);
      expect(done.leftOut, isFalse);
      final again = await extras(guides(), useGuides: true);
      expect(again.guides, 0);
      expect(again.leftOut, isFalse);
    });

    test('what this device has is kept', () async {
      await store.write('ai.instructions', 'Mine');
      await store.write('ai.prompts', <Object?>[]);
      await skills.insert((
        name: 'tidy',
        description: '',
        instructions: 'My own',
        tools: null,
      ));
      final done = await extras(guides(), useGuides: true);
      expect(done.leftOut, isTrue);
      expect(store.read(aiInstructionsSetting.key), 'Mine');
      expect(store.read(aiPromptsSetting.key), isEmpty);
      expect((await skills.all()).map((s) => s.instructions), ['My own']);
    });
  });

  for (final (what, part) in [
    ('a prompt list', 'ai.prompts'),
    ('a skill', 'skill'),
  ]) {
    test('$what of this device that differs is said to be kept', () async {
      if (part == 'skill') {
        await skills.insert((
          name: 'tidy',
          description: '',
          instructions: 'My own',
          tools: null,
        ));
      } else {
        await store.write(part, <Object?>[]);
      }
      final done = await extras(
        file({
          BackupPart.aiGuides: [
            if (part == 'skill')
              _skill('Tidy', 'Find doubles')
            else
              _setting(part, [
                {'label': 'Night', 'body': 'Ten songs'},
              ]),
          ],
        }),
        useGuides: true,
      );
      expect(done.guides, 0);
      expect(done.leftOut, isTrue);
    });
  }

  group('covers', () {
    test('a cover chosen while the import runs stays', () async {
      await addPlaylist('p1');
      final done = await extras(
        file(
          {
            BackupPart.customCovers: [_cover('playlist', 'p1', 1)],
          },
          pictures: {_key(1): _good},
        ),
        controller: _ChosenMeanwhile(
          covers,
          () => setCustomCover(db, 'playlist', 'p1', _key(9), now: 2),
        ),
      );
      expect(await customCoverKey(db, 'playlist', 'p1'), _key(9));
      expect(done.covers, 0);
      expect(done.leftOut, isTrue);
    });

    test('the same cover here is not said to be kept', () async {
      await addPlaylist('p1');
      await setCustomCover(db, 'playlist', 'p1', _key(1), now: 1);
      final done = await extras(
        file(
          {
            BackupPart.customCovers: [_cover('playlist', 'p1', 1)],
          },
          pictures: {_key(1): _good},
        ),
      );
      expect(done.leftOut, isFalse);
    });

    test('an item gets its cover, and one that has one keeps it', () async {
      await addPlaylist('p1');
      await addPlaylist('p2');
      await setCustomCover(db, 'playlist', 'p2', _key(9), now: 1);
      final done = await extras(
        file(
          {
            BackupPart.customCovers: [
              _cover('playlist', 'p1', 1),
              _cover('playlist', 'p2', 1),
              _cover('playlist', 'gone', 1),
              _cover('artist', encodeKey('abba'), 2),
              _cover('artist', encodeKey('queen'), 1),
            ],
          },
          pictures: {_key(1): _good, _key(2): _notAPicture},
        ),
      );
      expect(done.covers, 2);
      // The file that is no picture; the playlist is counted apart.
      expect(done.invalid, 1);
      expect(done.coversNoPlaylist, 1);
      expect(done.leftOut, isTrue);
      expect(done.failed, isEmpty);
      expect(await customCoverKey(db, 'playlist', 'p1'), startsWith('cd/'));
      expect(await customCoverKey(db, 'playlist', 'p2'), _key(9));
      expect(
        await customCoverKey(db, 'artist', encodeKey('queen')),
        startsWith('cd/'),
      );
      expect(await customCoverKey(db, 'artist', encodeKey('abba')), isNull);
    });

    String various(Object source) =>
        AlbumKey(vaArtistKey('$source/aaaaaaaa'), 'hits').encode();

    Map<BackupPart, List<Row>> variousArtists() => {
      BackupPart.sources: [
        source('dir-file', SourceKind.local, {'mount_root': '/music'}),
      ],
      BackupPart.customCovers: [_cover('album', various('dir-file'), 1)],
    };

    test('a Various Artists album names the source of this device', () async {
      final id = await addSource(db, uid: 'dir-here');
      await addMount(db, id, root: '/music');
      await extras(file(variousArtists(), pictures: {_key(1): _good}));
      expect(await customCoverKey(db, 'album', various(id)), isNotNull);
    });

    test('a cover of a source that is not here waits for the file', () async {
      final done = await extras(
        file(variousArtists(), pictures: {_key(1): _good}),
      );
      expect(done.coversWaiting, 1);
      expect(done.invalid, 0);
      expect(await count('custom_covers'), 0);
    });

    test('a cover that cannot be written does not stop the rest', () async {
      await addPlaylist('p1');
      await addPlaylist('p2');
      final done = await extras(
        file(
          {
            BackupPart.customCovers: [
              _cover('playlist', 'p1', 3),
              _cover('playlist', 'p2', 1),
            ],
            BackupPart.settings: [_setting('app.text_scale', 125)],
          },
          pictures: {_key(1): _good, _key(3): _breaks},
        ),
      );
      expect(done.failed, {BackupExtraPart.covers});
      expect(done.covers, 1);
      expect(store.read('app.text_scale'), 125);
    });
  });

  test('the parts read again end before the history', () async {
    final from = file({
      BackupPart.sources: [source('s', 'webdav')],
      BackupPart.tracks: [],
      BackupPart.plays: [for (var i = 0; i < 5; i++) play('p$i', 'none')],
      // No play has its song.
    }, dropped: 5);
    final reader = BackupFileReader(from, limits: const BackupLimits(rows: 2));
    await expectLater(
      reader.batches().drain<void>(),
      throwsA(isA<BackupTooLarge>()),
    );
    expect(
      (await reader.batchesOf({
        BackupPart.sources,
      }).toList()).map((b) => b.part),
      [BackupPart.sources],
    );
  });

  group('installed', () {
    test('what is over the held size is counted, not held', () async {
      final done = await extras(
        file({
          BackupPart.installed: [
            {'type': 'skin', 'install_id': 's', 'name': 'Skin'},
          ],
        }),
        maxHeld: 10,
      );
      expect(done.toAdd.skins.isEmpty, isTrue);
      expect(done.invalid, 1);
    });

    test('a repository whose address was cut is known', () async {
      await db.customStatement(
        'INSERT INTO plugin_repos (url, name, added_at, address_class) '
        "VALUES ('https://nas.local:8080/r?token=1', 'Home', 1, 'public')",
      );
      final done = await extras(
        file({
          BackupPart.installed: [
            {'type': 'repo', 'url': 'nas.local:8080', 'name': 'Home'},
          ],
        }),
      );
      expect(done.toAdd.repos.isEmpty, isTrue);
    });

    test('is named, cleaned, and adds nothing', () async {
      await db.customStatement(
        'INSERT INTO plugin_repos (url, name, added_at, address_class) '
        "VALUES ('https://here', 'Here', 1, 'public')",
      );
      final done = await extras(
        file({
          BackupPart.sources: [
            source('c1', 'subsonic', {
              'name': 'Home',
              'account': 'a',
              'root': 'http://nas',
            }),
          ],
          BackupPart.installed: [
            {'type': 'plugin', 'install_id': 'x', 'name': 'A\n"B\u202E'},
            {'type': 'repo', 'url': 'https://here', 'name': 'Here'},
            for (var i = 0; i < 1000; i++)
              {'type': 'skin', 'install_id': 's$i', 'name': 'Skin $i'},
          ],
        }),
      );
      expect(done.toAdd.plugins.first, ["A 'B"]);
      expect(done.toAdd.repos.isEmpty, isTrue);
      expect(done.toAdd.accounts.first, ['Home']);
      expect(done.toAdd.skins.first, hasLength(5));
      expect(done.toAdd.skins.more, 995);
      for (final table in ['plugins', 'skins', 'sources']) {
        expect(await count(table), 0, reason: table);
      }
      expect(await count('plugin_repos'), 1);
    });
  });
}
