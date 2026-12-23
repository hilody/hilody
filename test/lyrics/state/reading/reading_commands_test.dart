import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/reading/reading_commands.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late TrackId trackOne;

  setUp(() async {
    db = openTestDb();
    final source = await addSource(db);
    trackOne = TrackId(await addTrack(db, source, locator: 'one.flac'));
  });

  tearDown(() => db.close());

  ReadingCommands commandsOf() {
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    return container.read(readingCommandsProvider);
  }

  Future<List<TrackReadingPref>> rows() =>
      db.select(db.trackReadingPrefs).get();

  group('commands', () {
    test('two quick edits both stay', () async {
      final commands = commandsOf();
      final results = await Future.wait([
        commands.setTrackEnabled(trackOne, false),
        commands.setTrackStyle(trackOne, JaReadingStyle.romajiOnly),
        commands.setTrackSource(trackOne, ReadingSourceMode.onDeviceOnly),
      ]);
      expect(results, everyElement(isTrue));
      final row = (await rows()).single;
      expect(row.enabled, isFalse);
      expect(row.style, 'romajiOnly');
      expect(row.source, 'onDeviceOnly');
    });

    test('switch and style edits keep the song\'s AI plugin; another source '
        'drops it', () async {
      final commands = commandsOf();
      const plugin = (installId: 'p1', installedAt: 7);
      expect(await commands.setTrackAiPlugin(trackOne, plugin), isTrue);
      await commands.setTrackEnabled(trackOne, false);
      await commands.setTrackStyle(trackOne, JaReadingStyle.romajiOnly);
      await commands.setTrackSource(trackOne, ReadingSourceMode.aiPlugin);
      var row = (await rows()).single;
      expect(row.source, 'aiPlugin');
      expect((row.aiPlugin, row.aiPluginInstalledAt), ('p1', 7));

      await commands.setTrackSource(trackOne, ReadingSourceMode.auto);
      row = (await rows()).single;
      expect((row.aiPlugin, row.aiPluginInstalledAt), (null, null));

      await commands.setTrackAiPlugin(trackOne, plugin);
      await commands.setTrackSource(trackOne, null);
      expect((await rows()).single.aiPlugin, isNull);
    });

    test('a stored style this build lacks does not block writes', () async {
      await db
          .into(db.trackReadingPrefs)
          .insert(
            TrackReadingPrefsCompanion.insert(
              trackId: Value(trackOne.value),
              style: const Value('fromTheFuture'),
              updatedAt: 1,
            ),
          );
      final commands = commandsOf();
      expect(await commands.setTrackEnabled(trackOne, false), isTrue);
      expect((await rows()).single.enabled, isFalse);
    });

    test('a song that is gone reports a failed write', () async {
      final commands = commandsOf();
      expect(
        await commands.setTrackEnabled(const TrackId(999999), false),
        isFalse,
      );
    });
  });
}
