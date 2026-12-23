import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/lyrics/data/reading/reading_prefs_store.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/lyrics_choice_commands.dart';
import 'package:hilody/src/lyrics/state/reading/ai_reading_providers.dart';
import 'package:hilody/src/lyrics/state/reading/reading_prefs_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/lyrics/state/translation/translation_services_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_tune_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/state/text_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../database/support/test_db.dart';
import '../../lyrics_ui_host.dart' show syncedLyrics;
import 'translate_modal_host.dart';

export 'translate_modal_host.dart';

const gemini = ReadingPlugin(
  installId: 'gemini',
  name: 'Gemini',
  installedAt: 7,
  version: 1,
);
const claude = ReadingPlugin(
  installId: 'claude',
  name: 'Claude',
  installedAt: 9,
  version: 1,
);

class _Romanizer implements Romanizer {
  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async => ReadingBatch(
    lines: {for (final t in texts) t: const LineReading(text: 'romaji')},
    usedDictionary: true,
  );
}

/// An AI reading that shows what the test put in [ReadingRig.view] and records
/// what it was asked.
class _FakeAiReading extends TrackAiReading {
  _FakeAiReading(super.trackId, this.rig);

  final ReadingRig rig;

  @override
  TranslationView build() => ref.watch(rig.view);

  @override
  void retranslate() => rig.calls.add('rerun');

  @override
  void retry() => rig.calls.add('retry');
}

/// The "Dịch lời" modal over Japanese lyrics, a real database for the song's
/// choices, a fake plugin list and a fake AI reading.
class ReadingRig {
  ReadingRig._(this.db);

  final AppDatabase db;
  final view = box<TranslationView>(TranslationView.idle);
  final plugins = box<AsyncValue<List<ReadingPlugin>>>(
    const AsyncData([gemini, claude]),
  );
  final calls = <String>[];

  static Future<ReadingRig> create() async {
    final db = openTestDb();
    final source = await addSource(db);
    await addTrack(db, source, locator: 'one.flac');
    await addTrack(db, source, locator: 'two.flac');
    return ReadingRig._(db);
  }

  TranslateHost host({
    String line = '夜空に光る星',
    Lyrics? lyrics,
    ReadingPrefsStore? store,
    TranslateServices? services,
    TranslateTune? tune,
  }) => TranslateHost(
    services: services,
    tune: tune,
    lyrics: lyrics ?? syncedLyrics(3, text: (_) => line),
    extra: [
      appDatabaseProvider.overrideWithValue(db),
      romanizerProvider.overrideWithValue(_Romanizer()),
      lyricsClockProvider.overrideWithValue(() => 4242),
      readingPluginsProvider.overrideWith((ref) => ref.watch(plugins)),
      trackAiReadingProvider.overrideWith2((id) => _FakeAiReading(id, this)),
      if (store != null) readingPrefsStoreProvider.overrideWithValue(store),
    ],
  );

  /// The AI source for every song, with [plugin].
  Future<void> useAi(TranslateHost h, [ReadingPlugin? plugin]) async {
    await h.container
        .read(readingSourceProvider.notifier)
        .set(ReadingSourceMode.aiPlugin);
    await h.container
        .read(readingAiPluginProvider.notifier)
        .set(plugin?.choice);
  }

  Future<void> tap(WidgetTester tester, TranslateHost h, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await h.settle(tester);
  }

  /// Unmounts and lets drift close its watched queries.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }
}
