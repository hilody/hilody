import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/data/online/pin_store.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';
import 'package:hilody/src/lyrics/state/online/streaming_lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/ui/song_info/lyrics_preview_block.dart';
import 'package:hilody/src/lyrics/ui/song_info/lyrics_section_skeleton.dart';
import 'package:hilody/src/lyrics/ui/song_info/song_info_lyrics_section.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/data/store_test_support.dart';
import '../../../plugins/domain/plugin_test_support.dart';
import '../../../support/async_settle.dart';
import '../../support/lyrics_harness.dart';
import 'song_info_lyrics_host.dart' show modalLine, openLabel;

const _text = '[00:01.00] from the source\n[00:05.00] second line';

/// The "Lời bài hát" group of an online song whose own streaming plugin was
/// removed, over the real lyrics providers.
void main() {
  late LyricsHarness h;
  late String src;
  late TrackId track;

  setUp(() async {
    h = LyricsHarness();
    src = await h.installStreamingSource('ZingMP3');
    track = await h.addRemoteSong(src, 'vid1');
  });
  tearDown(() => h.dispose());

  Future<void> saveOwn() => OnlineCacheStore(h.db).putFound(
    SourceItem(installId: src, account: null, itemId: 'vid1').cacheKey,
    src,
    remoteId: 'vid1',
    syncedText: _text,
    now: h.clock.millisecondsSinceEpoch,
  );

  Future<void> removePlugin() async {
    h.container.listen(streamingLyricsSourcesProvider, (_, _) {});
    await h.container.read(pluginRowsProvider).remove(src);
    h.resolver.answers[track] = const Unplayable(
      UnplayableReason.sourceRemoved,
    );
  }

  Future<void> pumpSection(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: h.container,
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListView(
              children: [SongInfoLyricsSection(trackId: track.value)],
            ),
          ),
        ),
      ),
    );
    await pumpUntil(
      tester,
      () =>
          find.text('Lyrics').evaluate().isNotEmpty &&
          find.byType(LyricsSectionSkeleton).evaluate().isEmpty,
      what: 'the lyrics group to leave its skeleton',
    );
  }

  Text nameOf(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text));

  testWidgets('removed with saved lyrics: dimmed name, preview, full lyrics', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await saveOwn();
      await removePlugin();
    });
    await pumpSection(tester);
    final scheme = Theme.of(tester.element(find.byType(LyricsPreviewBlock)))
        .colorScheme;
    final style = nameOf(tester, 'ZingMP3').style!;
    expect(style.color, scheme.onSurfaceVariant);
    expect(style.fontWeight, FontWeight.w400);
    expect(find.text('from the source'), findsOneWidget);
    await tester.tap(find.text(openLabel));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(modalLine('second line'), findsOneWidget);
    expect(h.sourceLyrics.calls, isEmpty);
    expect(h.runner.calls, isEmpty);
  });

  testWidgets('removed with nothing saved: no lyrics yet', (tester) async {
    await tester.runAsync(removePlugin);
    await pumpSection(tester);
    expect(find.text('No lyrics yet'), findsOneWidget);
    expect(find.text('ZingMP3'), findsNothing);
  });

  testWidgets('installed: the name is normal, and a reinstall flips it back', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await saveOwn();
      await removePlugin();
    });
    await pumpSection(tester);
    expect(nameOf(tester, 'ZingMP3').style!.fontWeight, FontWeight.w400);

    await tester.runAsync(() async {
      final manifest = streamingManifest(
        script: {
          'music.search': 'search.js',
          'music.stream': 'stream.js',
          'music.lyrics': 'lyrics.js',
        },
      );
      (manifest['metadata']! as Map<String, Object?>)['name'] = 'ZingMP3';
      await h.container
          .read(pluginRowsProvider)
          .installOrRevive(
            src,
            draftOf(packageOf(manifest, const {'src/stream.js': 'x'})),
            PluginSource.repo('https://r.example.com/p.json', 'repo2'),
          );
      h.resolver.answers[track] = const Unplayable(UnplayableReason.remote);
    });
    await pumpUntil(
      tester,
      () =>
          find.text('ZingMP3').evaluate().isNotEmpty &&
          nameOf(tester, 'ZingMP3').style!.fontWeight == FontWeight.w500,
      what: 'the name back to normal weight',
    );
    final scheme = Theme.of(tester.element(find.byType(LyricsPreviewBlock)))
        .colorScheme;
    expect(
      nameOf(tester, 'ZingMP3').style!.color,
      isNot(scheme.onSurfaceVariant),
    );
  });

  testWidgets('a kept copy of another removed plugin keeps its wording', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await PinStore(h.db).put(
        track,
        providerId: 'plugin-gone',
        providerName: 'NetEase',
        remoteId: 'k',
        syncedText: '[00:01.00] kept line',
        now: 1,
      );
      await removePlugin();
    });
    await pumpSection(tester);
    expect(find.text('NetEase'), findsNothing);
    expect(find.textContaining('NetEase'), findsOneWidget);
    final row = tester.widget<Text>(find.textContaining('NetEase'));
    expect(row.style!.fontWeight, FontWeight.w500);
  });

  testWidgets(
    'a saved instrumental result keeps the area wording, not dimmed',
    (tester) async {
      await tester.runAsync(() async {
        await OnlineCacheStore(h.db).putFound(
          SourceItem(installId: src, account: null, itemId: 'vid1').cacheKey,
          src,
          remoteId: 'vid1',
          instrumental: true,
          now: h.clock.millisecondsSinceEpoch,
        );
        await removePlugin();
      });
      await pumpSection(tester);
      final row = tester.widget<Text>(find.textContaining('ZingMP3'));
      expect(row.data, contains('plugin removed'));
      expect(row.data, contains('Instrumental'));
      expect(row.style!.fontWeight, FontWeight.w500);
    },
  );
}
