import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/reading/reading_prefs_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/lyrics/state/translation/translation_providers.dart';
import 'package:hilody/src/lyrics/ui/song_info/full_lyrics_lines.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_scroll.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody/src/text/state/text_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/memory_settings_store.dart';
import '../lyrics_ui_host.dart';
import '../translation/translation_ui_host.dart';

class _MapRomanizer implements Romanizer {
  const _MapRomanizer(this.entries);
  final Map<String, LineReading> entries;

  @override
  Future<Map<String, LineReading>> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async => {
    for (final t in texts)
      if (entries.containsKey(t)) t: entries[t]!,
  };
}

class _FixedDictCatalog implements DictCatalog {
  const _FixedDictCatalog(this.status);

  final DictStatus status;

  @override
  DictStatus statusOf(ReadingLang lang) => status;

  @override
  Stream<DictStatus> watch(ReadingLang lang) => Stream.value(status);

  @override
  Future<void> download(ReadingLang lang) async {}

  @override
  Future<void> cancel(ReadingLang lang) async {}

  @override
  Future<void> remove(ReadingLang lang) async {}
}

void main() {
  testWidgets(
    'keeps active mid-song line anchored when cached translation toggles off -> on',
    (tester) async {
      const count = 24;
      const activeIndex = 12;
      final lyrics = syncedLyrics(count, text: (i) => 'Lyric line $i');
      final trMap = {
        for (var i = 0; i < count; i++)
          'Lyric line $i':
              'Translated line $i with extra words so line height grows clearly',
      };

      final host = LyricsUiHost(
        lyrics: LyricsShown(lyrics),
        line: activeIndex,
        extra: translationOverrides(),
      );

      // Pre-populate cached translation and keep a watcher alive before
      // translation is toggled on.
      host.container.read(viewBox.notifier).set(readyView(trMap));
      final cacheSub = host.container.listen(
        trackTranslationProvider(const TrackId(1)),
        (_, _) {},
      );
      addTearDown(cacheSub.close);

      const viewportHeight = 600.0;
      await host.pump(
        tester,
        SizedBox(
          height: viewportHeight,
          child: SyncedLyricsView(
            lyrics: lyrics,
            lineSize: 25,
            sidePadding: 24,
            viewportHeight: viewportHeight,
            dim: LyricsDim.light,
            align: LyricsAlign.start,
            autoReturn: LyricsAutoReturn.off,
            trackId: const TrackId(1),
          ),
        ),
        size: const Size(400, viewportHeight),
        disableAnimations: true,
      );
      await tester.pumpAndSettle();

      final viewTop = tester.getTopLeft(find.byType(SyncedLyricsView)).dy;
      final expectedAnchorY = viewTop + viewportHeight * lyricsAnchor;

      final beforeRect = tester.getRect(find.text('Lyric line $activeIndex'));
      final beforeAnchorY = beforeRect.top + beforeRect.height * lyricsAnchor;
      expect((beforeAnchorY - expectedAnchorY).abs(), lessThan(24));

      // Flip translation ON with cached data already present.
      await turnTranslationOn(host.container);
      await tester.pumpAndSettle();

      // Active line stays anchored near 40% instead of drifting downward.
      final trActiveRect = tester.getRect(
        find.bySemanticsLabel(
          'Lyric line $activeIndex, ${trMap['Lyric line $activeIndex']}',
        ),
      );
      final afterAnchorY =
          trActiveRect.top + trActiveRect.height * lyricsAnchor;
      expect((afterAnchorY - expectedAnchorY).abs(), lessThan(24));
    },
  );

  testWidgets(
    'keeps active mid-song line anchored when reading toggles on and changes height',
    (tester) async {
      const count = 24;
      const activeIndex = 12;
      final lyrics = syncedLyrics(count, text: (i) => '夜空に光る星 $i');
      final readings = {
        for (var i = 0; i < count; i++)
          '夜空に光る星 $i': const LineReading(
            ruby: [
              RubySpan(start: 0, end: 2, text: 'よぞら'),
              RubySpan(start: 3, end: 4, text: 'ひか'),
              RubySpan(start: 5, end: 6, text: 'ほし'),
            ],
            text: 'yozora ni hikaru hoshi',
          ),
      };

      final host = LyricsUiHost(
        lyrics: LyricsShown(lyrics),
        line: activeIndex,
        extra: [
          romanizerProvider.overrideWithValue(_MapRomanizer(readings)),
          dictCatalogProvider.overrideWithValue(
            const _FixedDictCatalog(DictDownloaded(sizeBytes: 100)),
          ),
        ],
      );
      // Start with reading disabled so lines have single-row height first.
      await host.container.read(readingEnabledProvider.notifier).set(false);

      const viewportHeight = 600.0;
      await host.pump(
        tester,
        SizedBox(
          height: viewportHeight,
          child: SyncedLyricsView(
            lyrics: lyrics,
            lineSize: 25,
            sidePadding: 24,
            viewportHeight: viewportHeight,
            dim: LyricsDim.light,
            align: LyricsAlign.start,
            autoReturn: LyricsAutoReturn.off,
            trackId: const TrackId(1),
          ),
        ),
        size: const Size(400, viewportHeight),
        disableAnimations: true,
      );
      await tester.pumpAndSettle();

      final viewTop = tester.getTopLeft(find.byType(SyncedLyricsView)).dy;
      final expectedAnchorY = viewTop + viewportHeight * lyricsAnchor;

      // Turn reading ON: every line grows with ruby + romaji.
      await host.container.read(readingEnabledProvider.notifier).set(true);
      await tester.pumpAndSettle();

      final activeRect = tester.getRect(
        find.bySemanticsLabel('夜空に光る星 $activeIndex').first,
      );
      final afterAnchorY = activeRect.top + activeRect.height * lyricsAnchor;
      expect((afterAnchorY - expectedAnchorY).abs(), lessThan(24));
    },
  );

  testWidgets(
    're-anchors active mid-song line after dismissing dictionary prompt',
    (tester) async {
      const count = 24;
      const activeIndex = 12;
      final lyrics = syncedLyrics(count, text: (i) => '夜空に光る星 $i');

      final host = LyricsUiHost(
        lyrics: LyricsShown(lyrics),
        line: activeIndex - 1,
        extra: [
          dictCatalogProvider.overrideWithValue(
            const _FixedDictCatalog(DictNotDownloaded()),
          ),
        ],
      );

      const viewportHeight = 600.0;
      await host.pump(
        tester,
        SizedBox(
          height: viewportHeight,
          child: SyncedLyricsView(
            lyrics: lyrics,
            lineSize: 25,
            sidePadding: 24,
            viewportHeight: viewportHeight,
            dim: LyricsDim.light,
            align: LyricsAlign.start,
            autoReturn: LyricsAutoReturn.off,
            trackId: const TrackId(1),
          ),
        ),
        size: const Size(400, viewportHeight),
        disableAnimations: true,
      );
      await tester.pumpAndSettle();

      expect(find.text('Dismiss'), findsOneWidget);

      // Advance playback while the prompt is visible so the active line is
      // anchored inside the reduced list viewport before dismissal.
      host.setLine(activeIndex);
      await tester.pumpAndSettle();

      final listBefore = tester.getRect(find.byType(Scrollable).first);
      final beforeRect = tester.getRect(find.text('夜空に光る星 $activeIndex'));
      final beforeAnchorY = beforeRect.top + beforeRect.height * lyricsAnchor;
      expect(
        (beforeAnchorY - (listBefore.top + listBefore.height * lyricsAnchor))
            .abs(),
        lessThan(4.0),
      );

      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();

      expect(find.text('Dismiss'), findsNothing);
      final viewTop = tester.getTopLeft(find.byType(SyncedLyricsView)).dy;
      final expectedAnchorY = viewTop + viewportHeight * lyricsAnchor;
      final activeRect = tester.getRect(find.text('夜空に光る星 $activeIndex'));
      final afterAnchorY = activeRect.top + activeRect.height * lyricsAnchor;
      expect((afterAnchorY - expectedAnchorY).abs(), lessThan(4.0));
    },
  );

  testWidgets(
    'FullLyricsLines scales timestamp column at 200% text scale without wrapping',
    (tester) async {
      const lyrics = Lyrics(
        lines: [
          LyricLine(Duration(minutes: 12, seconds: 34), 'First line'),
          LyricLine(Duration(minutes: 13, seconds: 45), 'Second line'),
        ],
        synced: true,
        origin: LyricsOrigin.lrc,
      );
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          trackReadingOverrideProvider.overrideWith(
            (ref, id) => Stream.value(TrackReadingOverride.empty),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, app) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: app!,
            ),
            home: const Scaffold(
              body: FullLyricsLines(
                lyrics: lyrics,
                stamps: true,
                selectable: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final stampFinder = find.text('12:34');
      expect(stampFinder, findsOneWidget);

      // The timestamp column scales with textScaler (44 * 2 = 88 dp).
      final box = tester.widget<ConstrainedBox>(
        find
            .ancestor(of: stampFinder, matching: find.byType(ConstrainedBox))
            .first,
      );
      expect(box.constraints.minWidth, closeTo(lyricsStampWidth * 2.0, 0.1));

      // Rendered timestamp fits on a single line without wrapping or overlapping
      // the lyric text beside it.
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: stampFinder, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      final boxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 5),
      );
      expect(boxes.length, 1);
      final stampRect = tester.getRect(stampFinder);
      final lyricRect = tester.getRect(find.text('First line'));
      expect(stampRect.right, lessThanOrEqualTo(lyricRect.left));
    },
  );
}
