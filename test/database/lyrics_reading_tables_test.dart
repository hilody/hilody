import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';

import 'support/test_db.dart';

void main() {
  late AppDatabase db;
  late int source;
  late int track;

  setUp(() async {
    db = openTestDb();
    source = await addSource(db);
    track = await addTrack(db, source, locator: 'song.flac');
  });
  tearDown(() => db.close());

  group('lyrics_readings', () {
    test('stores engine and plugin readings keyed by (content_hash, source, language)', () async {
      await db
          .into(db.lyricsReadings)
          .insert(
            LyricsReadingsCompanion.insert(
              contentHash: 'hash-1',
              source: 'engine',
              language: 'ja',
              linesJson: '{"夜空の星":{"text":"yozora no hoshi"}}',
              engineVersion: const Value('1.0.0'),
              dictVersion: const Value('ja-ipadic-1'),
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.lyricsReadings)
          .insert(
            LyricsReadingsCompanion.insert(
              contentHash: 'hash-1',
              source: 'plugin-ai-1',
              language: 'ja',
              linesJson: '{"夜空の星":{"text":"yozora no hoshi"}}',
              settingsJson: const Value('{"pluginVersion":2}'),
              complete: const Value(false),
              updatedAt: 2000,
            ),
          );

      final rows = await db.select(db.lyricsReadings).get();
      expect(rows, hasLength(2));
      final engineRow = rows.singleWhere((r) => r.source == 'engine');
      expect(engineRow.engineVersion, '1.0.0');
      expect(engineRow.dictVersion, 'ja-ipadic-1');
      expect(engineRow.settingsJson, isNull);
      expect(engineRow.complete, isTrue);

      final pluginRow = rows.singleWhere((r) => r.source == 'plugin-ai-1');
      expect(pluginRow.engineVersion, isNull);
      expect(pluginRow.dictVersion, isNull);
      expect(pluginRow.settingsJson, '{"pluginVersion":2}');
      expect(pluginRow.complete, isFalse);
    });

    test(
      'enforces language length (2..7) and lines_json size cap CHECKs',
      () async {
        await expectLater(
          db.customStatement(
            "INSERT INTO lyrics_readings (content_hash, source, language, lines_json, updated_at) "
            "VALUES ('h', 'engine', 'x', '{}', 1)",
          ),
          throwsConstraint('CHECK'),
        );
        await expectLater(
          db.customStatement(
            "INSERT INTO lyrics_readings (content_hash, source, language, lines_json, updated_at) "
            "VALUES ('h', 'engine', '12345678', '{}', 1)",
          ),
          throwsConstraint('CHECK'),
        );
        await expectLater(
          db.customStatement(
            'INSERT INTO lyrics_readings (content_hash, source, language, lines_json, updated_at) '
            "VALUES ('h', 'engine', 'ja', ?, 1)",
            ['a' * (ReadingLimits.maxLinesJsonLength + 1)],
          ),
          throwsConstraint('CHECK'),
        );
      },
    );
  });

  group('track_reading_prefs', () {
    test(
      'allows nullable switch, style, and source overrides per track',
      () async {
        await db
            .into(db.trackReadingPrefs)
            .insert(
              TrackReadingPrefsCompanion.insert(
                trackId: Value(track),
                updatedAt: 100,
              ),
            );
        final initial = await db.select(db.trackReadingPrefs).getSingle();
        expect(initial.trackId, track);
        expect(initial.enabled, isNull);
        expect(initial.style, isNull);
        expect(initial.source, isNull);

        await db
            .into(db.trackReadingPrefs)
            .insertOnConflictUpdate(
              TrackReadingPrefsCompanion.insert(
                trackId: Value(track),
                enabled: const Value(false),
                style: const Value('romajiOnly'),
                source: const Value(ReadingSourceModeValues.onDeviceOnly),
                updatedAt: 200,
              ),
            );
        final updated = await db.select(db.trackReadingPrefs).getSingle();
        expect(updated.enabled, isFalse);
        expect(updated.style, 'romajiOnly');
        expect(updated.source, ReadingSourceModeValues.onDeviceOnly);
      },
    );

    test(
      'rejects invalid source values via CHECK and missing track via FK',
      () async {
        await expectLater(
          db.customStatement(
            "INSERT INTO track_reading_prefs (track_id, source, updated_at) "
            "VALUES (?, 'bogus', 1)",
            [track],
          ),
          throwsConstraint('CHECK'),
        );
        await expectLater(
          db.customStatement(
            'INSERT INTO track_reading_prefs (track_id, updated_at) VALUES (999999, 1)',
          ),
          throwsConstraint('FOREIGN KEY'),
        );
      },
    );
  });
}
