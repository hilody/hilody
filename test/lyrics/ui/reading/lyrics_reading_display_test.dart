import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/reading/reading_prefs_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_credit_line.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/lyrics/ui/plain_lyrics_view.dart';
import 'package:hilody/src/lyrics/ui/song_info/full_lyrics_lines.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/queue_neighbours.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/up_next_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_size.dart';
import 'package:hilody/src/lyrics/state/translation/translation_settings.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody/src/text/state/text_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/memory_settings_store.dart';
import '../lyrics_ui_host.dart';
import '../translation/translation_ui_host.dart';

final _downloadButton = find.byWidgetPredicate(
  (w) => w is KIconButton && w.tooltip == 'Download Japanese dictionary',
);

/// What the deck reads beside the lyrics.
final _deckOverrides = [
  nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
  upNextProvider.overrideWithValue(const NoNeighbour()),
];

NowPlayingDeck _deck() =>
    NowPlayingDeck(onQueue: () {}, onInfo: () {}, lyricsPage: true);

/// Frames for a change to show; a spinning ring never settles.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

class _MapRomanizer implements Romanizer {
  const _MapRomanizer(this.entries);

  final Map<String, LineReading> entries;

  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async => ReadingBatch(
    lines: {
      for (final t in texts)
        if (entries.containsKey(t)) t: entries[t]!,
    },
    usedDictionary: true,
  );
}

class _RecordingDictCatalog implements DictCatalog {
  _RecordingDictCatalog({this.status = const DictNotDownloaded()});

  final DictStatus status;
  final downloaded = <ReadingLang>[];

  @override
  DictStatus statusOf(ReadingLang lang) => status;

  @override
  Stream<DictStatus> watch(ReadingLang lang) => Stream.value(status);

  @override
  Future<bool> download(ReadingLang lang) async {
    downloaded.add(lang);
    return false;
  }

  @override
  Future<void> cancel(ReadingLang lang) async {}

  @override
  Future<void> remove(ReadingLang lang) async {}
}

/// A catalog whose Japanese state a test drives; a download ends when the test
/// says so.
class _LiveCatalog extends _RecordingDictCatalog {
  final _changes = StreamController<DictStatus>.broadcast();
  DictStatus now = const DictNotDownloaded();
  Completer<bool> done = Completer<bool>();
  final cancelled = <ReadingLang>[];

  /// What a cancel leaves on disk.
  DictStatus left = const DictNotDownloaded();

  @override
  DictStatus statusOf(ReadingLang lang) => now;

  @override
  Stream<DictStatus> watch(ReadingLang lang) => Stream.multi((out) {
    out.add(now);
    final sub = _changes.stream.listen(out.add);
    out.onCancel = sub.cancel;
  });

  void set(DictStatus status) => _changes.add(now = status);

  @override
  Future<bool> download(ReadingLang lang) {
    downloaded.add(lang);
    set(const DictDownloading());
    done = Completer<bool>();
    return done.future;
  }

  @override
  Future<void> cancel(ReadingLang lang) async {
    cancelled.add(lang);
    set(left);
    if (!done.isCompleted) done.complete(true);
  }

  void end(DictStatus status) {
    set(status);
    done.complete(false);
  }
}

const _jaLine1 = '夜空に光る星';
const _jaLine2 = '君の声が聞こえる';
const _zhLine = '月亮照亮小路';
const _koLine = '별이 빛나는 밤';

final _sampleMap = <String, LineReading>{
  _jaLine1: const LineReading(
    ruby: [
      RubySpan(start: 0, end: 2, text: 'よぞら'),
      RubySpan(start: 3, end: 4, text: 'ひか'),
      RubySpan(start: 5, end: 6, text: 'ほし'),
    ],
    text: 'yozora ni hikaru hoshi',
  ),
  _jaLine2: const LineReading(
    ruby: [
      RubySpan(start: 0, end: 1, text: 'きみ'),
      RubySpan(start: 2, end: 3, text: 'こえ'),
      RubySpan(start: 4, end: 5, text: 'き'),
    ],
    text: 'kimi no koe ga kikoeru',
  ),
  _zhLine: const LineReading(
    ruby: [
      RubySpan(start: 0, end: 1, text: 'yuè'),
      RubySpan(start: 1, end: 2, text: 'liang'),
    ],
    text: 'yuèliang zhàoliàng xiǎo lù',
  ),
  _koLine: const LineReading(text: 'byeori binnaneun bam'),
};

Lyrics _jaSynced() => const Lyrics(
  lines: [
    LyricLine(Duration(seconds: 0), _jaLine1),
    LyricLine(Duration(seconds: 4), _jaLine2),
  ],
  synced: true,
  origin: LyricsOrigin.lrc,
);

void main() {
  group('transliteration display across lyrics surfaces', () {
    testWidgets('shows ruby above kanji and hides it when toggled off', (
      tester,
    ) async {
      final host = LyricsUiHost(
        lyrics: LyricsShown(_jaSynced()),
        line: 0,
        extra: [romanizerProvider.overrideWithValue(_MapRomanizer(_sampleMap))],
      );

      await host.pump(
        tester,
        const LyricsBody(surface: KLyricsSurface.screen),
        size: const Size(390, 844),
      );
      await tester.pumpAndSettle();

      // Ruby sits directly above its base kanji, and romaji sits below.
      final rubyRect = tester.getRect(find.text('よぞら'));
      final baseRect = tester.getRect(find.text('夜空'));
      final romajiRect = tester.getRect(find.text('yozora ni hikaru hoshi'));
      expect(rubyRect.bottom, lessThanOrEqualTo(baseRect.top + 0.5));
      expect(romajiRect.top, greaterThanOrEqualTo(baseRect.bottom));

      // Turning transliteration off removes both ruby and romaji.
      await host.container.read(readingEnabledProvider.notifier).set(false);
      await tester.pumpAndSettle();

      expect(find.text('よぞら'), findsNothing);
      expect(find.text('yozora ni hikaru hoshi'), findsNothing);
      expect(find.text(_jaLine1), findsOneWidget);
    });

    testWidgets('a song switched on stays off with the global toggle off', (
      tester,
    ) async {
      final host = LyricsUiHost(
        lyrics: LyricsShown(_jaSynced()),
        line: 0,
        reading: const TrackReadingOverride(enabled: true),
        extra: [romanizerProvider.overrideWithValue(_MapRomanizer(_sampleMap))],
      );
      await host.container.read(readingEnabledProvider.notifier).set(false);

      await host.pump(
        tester,
        const LyricsBody(surface: KLyricsSurface.screen),
        size: const Size(390, 844),
      );
      await tester.pumpAndSettle();

      expect(find.text('yozora ni hikaru hoshi'), findsNothing);
      expect(find.text(_jaLine1), findsOneWidget);
    });

    testWidgets('respects per-language styles on mobile and desktop layouts', (
      tester,
    ) async {
      const zhLyrics = Lyrics(
        lines: [LyricLine(Duration.zero, _zhLine)],
        synced: false,
        origin: LyricsOrigin.lrc,
      );
      final host = LyricsUiHost(
        lyrics: LyricsShown(zhLyrics),
        extra: [romanizerProvider.overrideWithValue(_MapRomanizer(_sampleMap))],
      );

      // Linux/desktop width (>= 1200) with desktop tab surface.
      await host.pump(
        tester,
        const LyricsBody(surface: KLyricsSurface.tab),
        size: const Size(1280, 800),
      );
      await tester.pumpAndSettle();

      // Default zh style is pinyinUnder: line shown, ruby hidden.
      expect(find.text('yuèliang zhàoliàng xiǎo lù'), findsOneWidget);
      expect(find.text('yuè'), findsNothing);

      // Switch zh style to pinyinBoth: both ruby and line appear.
      await host.container
          .read(readingZhStyleProvider.notifier)
          .set(ZhReadingStyle.pinyinBoth);
      await tester.pumpAndSettle();
      expect(find.text('yuè'), findsOneWidget);
      expect(find.text('yuèliang zhàoliàng xiǎo lù'), findsOneWidget);

      // Switch zh style to pinyinAbove: ruby stays, line hides.
      await host.container
          .read(readingZhStyleProvider.notifier)
          .set(ZhReadingStyle.pinyinAbove);
      await tester.pumpAndSettle();
      expect(find.text('yuè'), findsOneWidget);
      expect(find.text('yuèliang zhàoliàng xiǎo lù'), findsNothing);
    });

    testWidgets(
      'Thay dòng places small original, reading line, then main translation without ruby',
      (tester) async {
        const translationText = 'Ngôi sao sáng trên bầu trời đêm';
        final host = LyricsUiHost(
          lyrics: LyricsShown(_jaSynced()),
          line: 0,
          extra: [
            romanizerProvider.overrideWithValue(_MapRomanizer(_sampleMap)),
            ...translationOverrides(),
          ],
        );
        host.container
            .read(viewBox.notifier)
            .set(readyView({_jaLine1: translationText}));
        await turnTranslationOn(host.container, replace: true);

        await host.pump(
          tester,
          const LyricsBody(surface: KLyricsSurface.screen),
          size: const Size(390, 844),
        );
        await tester.pumpAndSettle();

        // No furigana over the small original in Thay dòng.
        expect(find.text('よぞら'), findsNothing);

        final origRect = tester.getRect(find.text(_jaLine1));
        final romajiRect = tester.getRect(find.text('yozora ni hikaru hoshi'));
        final trRect = tester.getRect(find.text(translationText));
        expect(romajiRect.top, greaterThanOrEqualTo(origRect.bottom - 1));
        expect(trRect.top, greaterThanOrEqualTo(romajiRect.bottom - 1));

        // Small original and reading line share the same font size in Thay dòng.
        final origStyle = tester
            .widget<AnimatedDefaultTextStyle>(
              find
                  .ancestor(
                    of: find.text(_jaLine1),
                    matching: find.byType(AnimatedDefaultTextStyle),
                  )
                  .first,
            )
            .style;
        final romajiStyle = tester
            .widget<AnimatedDefaultTextStyle>(
              find
                  .ancestor(
                    of: find.text('yozora ni hikaru hoshi'),
                    matching: find.byType(AnimatedDefaultTextStyle),
                  )
                  .first,
            )
            .style;
        expect(romajiStyle.fontSize, origStyle.fontSize);
      },
    );

    testWidgets(
      'renders reading line on NowPlayingLyricLine in normal and Thay dòng modes',
      (tester) async {
        const translationText = 'Star shining in the night sky';
        final host = LyricsUiHost(
          lyrics: LyricsShown(_jaSynced()),
          line: 0,
          extra: [
            romanizerProvider.overrideWithValue(_MapRomanizer(_sampleMap)),
            ...translationOverrides(),
          ],
        );
        host.container
            .read(viewBox.notifier)
            .set(readyView({_jaLine1: translationText}));
        await turnTranslationOn(host.container, replace: true);

        await host.pump(
          tester,
          NowPlayingLyricLine(onOpenLyrics: () {}),
          size: const Size(390, 844),
        );
        await tester.pumpAndSettle();

        // No furigana in the compact Now Playing line; original -> romaji -> translation.
        expect(find.text('よぞら'), findsNothing);
        final origRect = tester.getRect(find.text(_jaLine1));
        final romRect = tester.getRect(find.text('yozora ni hikaru hoshi'));
        final trRect = tester.getRect(find.text(translationText));
        expect(romRect.top, greaterThanOrEqualTo(origRect.bottom - 1));
        expect(trRect.top, greaterThanOrEqualTo(romRect.bottom - 1));

        // The reading row follows the small original's size.
        await host.container
            .read(translationSizeProvider.notifier)
            .set(TranslationSize.large);
        await tester.pumpAndSettle();
        for (final small in [_jaLine1, 'yozora ni hikaru hoshi']) {
          expect(tester.widget<Text>(find.text(small)).style!.fontSize, 14);
        }
      },
    );

    testWidgets('under the title the reading has a row of its own', (
      tester,
    ) async {
      final host = LyricsUiHost(
        lyrics: LyricsShown(_jaSynced()),
        line: 0,
        extra: [romanizerProvider.overrideWithValue(_MapRomanizer(_sampleMap))],
      );
      await host.pump(
        tester,
        Center(child: NowPlayingLyricLine.underTitle(onOpenLyrics: () {})),
        size: const Size(390, 844),
      );
      await tester.pumpAndSettle();

      final line = find.text(_jaLine1);
      final reading = find.text('yozora ni hikaru hoshi');
      expect(tester.getSize(line).height, 24);
      expect(tester.getSize(reading).height, 16);
      expect(tester.getTopLeft(reading).dy, tester.getBottomLeft(line).dy);
      expect(tester.widget<Text>(reading).maxLines, 1);
      expect(tester.widget<Text>(reading).textAlign, TextAlign.start);
      expect(tester.getSize(find.byType(NowPlayingLyricLine)).height, 56);
    });

    testWidgets(
      'the deck line has no ruby, its reading under it, and keeps its height',
      (tester) async {
        const kanaLine = 'さよなら また あした';
        const mixedLyrics = Lyrics(
          lines: [
            LyricLine(Duration(seconds: 0), _jaLine1),
            LyricLine(Duration(seconds: 4), kanaLine),
            LyricLine(Duration(seconds: 8), _jaLine2),
          ],
          synced: true,
          origin: LyricsOrigin.lrc,
        );
        final host = LyricsUiHost(
          lyrics: LyricsShown(mixedLyrics),
          line: 0,
          extra: [
            ..._deckOverrides,
            romanizerProvider.overrideWithValue(
              _MapRomanizer({
                ..._sampleMap,
                kanaLine: const LineReading(text: 'sayonara mata ashita'),
              }),
            ),
          ],
        );

        await host.pump(tester, _deck(), size: const Size(390, 844));
        await tester.pumpAndSettle();

        expect(find.text('よぞら'), findsNothing);
        expect(find.text(_jaLine1), findsOneWidget);
        expect(find.text('yozora ni hikaru hoshi'), findsOneWidget);
        final heightOnRubyLine = tester.getSize(find.byType(KBottomDeck));

        host.setLine(1);
        await tester.pumpAndSettle();
        expect(find.text(kanaLine), findsOneWidget);
        expect(tester.getSize(find.byType(KBottomDeck)), heightOnRubyLine);
      },
    );

    testWidgets(
      'shows dictionary download prompt once, invokes callback, and dismisses',
      (tester) async {
        final catalog = _RecordingDictCatalog();
        ReadingLang? tappedLang;
        final host = LyricsUiHost(
          lyrics: LyricsShown(_jaSynced()),
          line: 0,
          extra: [
            dictionariesPublishedProvider.overrideWithValue(true),
            dictCatalogProvider.overrideWithValue(catalog),
          ],
        );

        await host.pump(
          tester,
          SyncedLyricsView(
            lyrics: _jaSynced(),
            lineSize: 25,
            sidePadding: 24,
            viewportHeight: 600,
            dim: LyricsDim.light,
            align: LyricsAlign.start,
            autoReturn: LyricsAutoReturn.off,
            trackId: const TrackId(1),
            onDownloadDict: (lang) => tappedLang = lang,
          ),
          size: const Size(390, 844),
          textScale: 2.0,
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.text(
            'Kanji has no reading yet: Japanese dictionary not downloaded',
          ),
          findsOneWidget,
        );

        await tester.tap(_downloadButton);
        await tester.pump();
        expect(tappedLang, ReadingLang.ja);

        await tester.tap(find.text('Dismiss'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Kanji has no reading yet: Japanese dictionary not downloaded',
          ),
          findsNothing,
        );
      },
    );

    Future<_LiveCatalog> pumpPrompt(
      WidgetTester tester, {
      Lyrics? lyrics,
      Size size = const Size(390, 844),
      double textScale = 1,
      Locale? locale,
    }) async {
      final catalog = _LiveCatalog();
      final host = LyricsUiHost(
        lyrics: LyricsShown(lyrics ?? _jaSynced()),
        line: 0,
        extra: [
          dictionariesPublishedProvider.overrideWithValue(true),
          dictCatalogProvider.overrideWithValue(catalog),
          romanizerProvider.overrideWithValue(const _MapRomanizer({})),
        ],
      );
      await host.pump(
        tester,
        const LyricsBody(surface: KLyricsSurface.screen),
        size: size,
        textScale: textScale,
        locale: locale,
      );
      await tester.pumpAndSettle();
      return catalog;
    }

    final notice = find.textContaining('dictionary not downloaded');
    final cancelButton = find.byWidgetPredicate(
      (w) =>
          w is KIconButton &&
          w.tooltip == 'Cancel download of Japanese dictionary',
    );
    DictDownloading at(int percent) =>
        DictDownloading(DownloadProgress.downloading(percent, 100));
    final running = find.textContaining('Downloading the Japanese');

    testWidgets('LyricsDictPrompt shows its own download until it is done', (
      tester,
    ) async {
      final catalog = await pumpPrompt(tester);
      await tester.tap(_downloadButton);
      await _frames(tester);
      expect(
        find.text('Waiting to download the Japanese dictionary…'),
        findsOneWidget,
      );
      expect(_downloadButton, findsNothing);
      expect(find.text('Dismiss'), findsNothing);
      catalog.set(at(42));
      await tester.pump();
      await tester.pump();
      expect(
        find.text('Downloading the Japanese dictionary 42 %'),
        findsOneWidget,
      );
      catalog.set(const DictDownloading(DownloadProgress.installing()));
      await tester.pump();
      await tester.pump();
      expect(find.text('Installing the Japanese dictionary…'), findsOneWidget);
      expect(cancelButton, findsNothing);
      catalog.end(const DictDownloaded(sizeBytes: 1, version: 'a'));
      await _frames(tester);
      expect(notice, findsNothing);
    });

    testWidgets('LyricsDictPrompt shows a download started in Settings', (
      tester,
    ) async {
      final catalog = await pumpPrompt(tester);
      catalog.set(at(10));
      await _frames(tester);
      expect(
        find.text('Downloading the Japanese dictionary 10 %'),
        findsOneWidget,
      );
    });

    testWidgets('a failed download is told and can be tried again', (
      tester,
    ) async {
      final catalog = await pumpPrompt(tester);
      await tester.tap(_downloadButton);
      await tester.pump();
      catalog.end(const DictError(DictErrorKind.network));
      await _frames(tester);
      expect(
        find.text('Download failed. Check your network and try again.'),
        findsOneWidget,
      );
      final red = find.text(
        "Couldn't download the dictionary. Check your network and try again.",
      );
      expect(
        tester.widget<Text>(red).style?.color,
        Theme.of(tester.element(red)).colorScheme.error,
      );
      expect(find.text('Dismiss'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is KIconButton && w.icon == KIcons.refresh,
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Try again'));
      await _frames(tester);
      expect(catalog.downloaded, [ReadingLang.ja, ReadingLang.ja]);
      catalog.end(const DictDownloaded(sizeBytes: 1, version: 'a'));
      await _frames(tester);
    });

    testWidgets('Dismiss hides a failed reminder', (tester) async {
      final catalog = await pumpPrompt(tester);
      catalog.set(const DictError(DictErrorKind.network));
      await _frames(tester);
      await tester.tap(find.text('Dismiss'));
      await _frames(tester);
      expect(find.text('Dismiss'), findsNothing);
      expect(find.textContaining("Couldn't download"), findsNothing);
    });

    for (final locale in const [Locale('vi'), Locale('en')]) {
      testWidgets('a failed reminder fits 320 px at 200% in $locale', (
        tester,
      ) async {
        final catalog = await pumpPrompt(
          tester,
          size: const Size(320, 844),
          textScale: 2,
          locale: locale,
        );
        catalog.set(const DictError(DictErrorKind.network));
        await _frames(tester);
        final l = lookupAppLocalizations(locale);
        expect(find.text(l.lyricsReadingDictDismiss), findsOneWidget);
        expect(find.byIcon(KIcons.refresh), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the retry button on the reminder downloads again', (
      tester,
    ) async {
      final catalog = await pumpPrompt(tester);
      catalog.set(const DictError(DictErrorKind.network));
      await _frames(tester);
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is KIconButton && w.tooltip == 'Try again: Japanese dictionary',
        ),
      );
      await _frames(tester);
      expect(catalog.downloaded, [ReadingLang.ja]);
      catalog.end(const DictDownloaded(sizeBytes: 1, version: 'a'));
      await _frames(tester);
    });

    testWidgets('the reminder is a live region except for per cents', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final catalog = await pumpPrompt(tester);
      for (final (status, text, live) in <(DictStatus, String, bool)>[
        (const DictDownloading(), 'Waiting to download', true),
        (at(42), 'Downloading the Japanese', false),
        (
          const DictDownloading(DownloadProgress.installing()),
          'Installing the Japanese',
          true,
        ),
        (
          const DictError(DictErrorKind.network),
          "Couldn't download the dictionary",
          true,
        ),
      ]) {
        catalog.set(status);
        await _frames(tester);
        expect(
          tester
              .getSemantics(find.textContaining(text).first)
              .flagsCollection
              .isLiveRegion,
          live,
          reason: text,
        );
      }
      semantics.dispose();
    });

    testWidgets('the Chinese reminder names its dictionary and its failure', (
      tester,
    ) async {
      final catalog = await pumpPrompt(
        tester,
        lyrics: const Lyrics(
          lines: [LyricLine(Duration.zero, _zhLine)],
          synced: true,
          origin: LyricsOrigin.lrc,
        ),
      );
      Finder button(String tooltip) => find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == tooltip,
      );
      expect(button('Download Chinese dictionary'), findsOneWidget);
      catalog.set(const DictError(DictErrorKind.corrupt));
      await _frames(tester);
      expect(
        find.text('Dictionary unavailable. Try downloading again.'),
        findsOneWidget,
      );
      expect(button('Try again: Chinese dictionary'), findsOneWidget);
    });

    testWidgets('a download that does not load is told', (tester) async {
      final catalog = await pumpPrompt(tester);
      await tester.tap(_downloadButton);
      await tester.pump();
      catalog.end(const DictDownloaded(sizeBytes: 1, version: 'a'));
      await _frames(tester);
      expect(find.text('Try again'), findsNothing);
      // The engine refuses the files at the first read.
      catalog.set(const DictError(DictErrorKind.loadFailed));
      await _frames(tester);
      expect(
        find.text(
          lookupAppLocalizations(const Locale('en')).lyricsReadingDictError,
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Try again'));
      await _frames(tester);
      expect(catalog.downloaded, [ReadingLang.ja, ReadingLang.ja]);
      catalog.end(const DictDownloaded(sizeBytes: 1, version: 'b'));
      await _frames(tester);
    });

    for (final (name, fromPrompt) in [
      ('started elsewhere', false),
      ('started on the prompt', true),
    ]) {
      testWidgets('a download $name that fails to load is told once', (
        tester,
      ) async {
        final catalog = await pumpPrompt(tester);
        if (fromPrompt) {
          await tester.tap(_downloadButton);
        } else {
          catalog.set(at(90));
        }
        await _frames(tester);
        catalog.set(const DictDownloading(DownloadProgress.installing()));
        await _frames(tester);
        const broken = DictError(DictErrorKind.loadFailed);
        fromPrompt ? catalog.end(broken) : catalog.set(broken);
        // A second note would replace the first, so every one is collected.
        final notes = <Widget>{};
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          notes.addAll(
            tester
                .widgetList<SnackBar>(find.byType(SnackBar))
                .map((s) => s.content),
          );
        }
        expect(notes, hasLength(1));
      });
    }

    testWidgets('a Cantonese song says nothing of the Chinese dictionary', (
      tester,
    ) async {
      final catalog = await pumpPrompt(
        tester,
        lyrics: Lyrics(
          lines: const [LyricLine(Duration.zero, _zhLine)],
          synced: true,
          origin: LyricsOrigin.online,
          online: OnlineLyricsRef(
            providerId: 'p',
            providerName: 'Plugin',
            remoteId: 'r',
            how: OnlineHow.auto,
            reading: LyricsReading(
              source: const PluginReadingSource(installId: 'p'),
              language: 'yue',
              byText: const {_zhLine: LineReading(text: 'jyut6 loeng6')},
            ),
          ),
        ),
      );
      catalog.set(const DictDownloaded(sizeBytes: 1, version: 'a'));
      await _frames(tester);
      expect(find.text('jyut6 loeng6'), findsWidgets);
      catalog.set(const DictError(DictErrorKind.loadFailed));
      await _frames(tester);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('a dismissed LyricsDictPrompt stays gone while downloading', (
      tester,
    ) async {
      final catalog = await pumpPrompt(tester);
      await tester.tap(find.text('Dismiss'));
      await _frames(tester);
      catalog.set(at(50));
      await _frames(tester);
      expect(notice, findsNothing);
      expect(running, findsNothing);
    });

    testWidgets('a cancelled download brings the reminder back', (
      tester,
    ) async {
      final catalog = await pumpPrompt(tester);
      await tester.tap(_downloadButton);
      await _frames(tester);
      expect(find.text('Dismiss'), findsNothing);
      await tester.tap(cancelButton);
      await _frames(tester);
      expect(catalog.cancelled, [ReadingLang.ja]);
      expect(notice, findsOneWidget);
      expect(find.text('Dismiss'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a retry cancelled over a load failure says nothing', (
      tester,
    ) async {
      final catalog = await pumpPrompt(tester);
      const broken = DictError(DictErrorKind.loadFailed);
      catalog
        ..left = broken
        ..set(broken);
      await _frames(tester);
      // The failure itself is told once; put that note away.
      ScaffoldMessenger.of(tester.element(find.byType(LyricsBody)))
          .removeCurrentSnackBar();
      await _frames(tester);
      expect(find.byType(SnackBar), findsNothing);
      // Started and cancelled in Settings.
      catalog.set(at(10));
      await _frames(tester);
      await catalog.cancel(ReadingLang.ja);
      await _frames(tester);
      expect(find.byType(SnackBar), findsNothing);
      // Started here: by the "Try again" of a failure, cancelled on the prompt.
      catalog.set(const DictDownloaded(sizeBytes: 1, version: 'a'));
      await _frames(tester);
      catalog.set(broken);
      await _frames(tester);
      await tester.tap(find.text('Try again'));
      await _frames(tester);
      await tester.tap(cancelButton);
      await _frames(tester);
      await tester.pumpAndSettle();
      expect(catalog.downloaded, [ReadingLang.ja]);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets(
      'LyricsDictPrompt stays on one row on mobile at 1.0x and stacks buttons at 2.0x',
      (tester) async {
        const noticeText =
            'Kanji has no reading yet: Japanese dictionary not downloaded';
        final catalog = _RecordingDictCatalog();
        final host = LyricsUiHost(
          lyrics: LyricsShown(_jaSynced()),
          line: 0,
          extra: [
            dictionariesPublishedProvider.overrideWithValue(true),
            dictCatalogProvider.overrideWithValue(catalog),
          ],
        );

        Widget buildView() => SyncedLyricsView(
          lyrics: _jaSynced(),
          lineSize: 25,
          sidePadding: 24,
          viewportHeight: 600,
          dim: LyricsDim.light,
          align: LyricsAlign.start,
          autoReturn: LyricsAutoReturn.off,
          trackId: const TrackId(1),
        );

        // Mobile at 1.0x: message and buttons share a single row.
        await host.pump(
          tester,
          buildView(),
          size: const Size(390, 844),
          textScale: 1.0,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final msg1 = tester.getRect(find.text(noticeText));
        final dismiss1 = tester.getRect(find.text('Dismiss'));
        final download1 = tester.getRect(_downloadButton);
        expect(dismiss1.left, greaterThanOrEqualTo(msg1.right - 0.5));
        expect(download1.left, greaterThanOrEqualTo(dismiss1.right - 0.5));
        expect(dismiss1.top, lessThan(msg1.bottom));
        expect(dismiss1.bottom, greaterThan(msg1.top));

        // Mobile at 2.0x: large text stacks buttons under the message without
        // overflow.
        await host.pump(
          tester,
          buildView(),
          size: const Size(390, 844),
          textScale: 2.0,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final msg2 = tester.getRect(find.text(noticeText));
        final dismiss2 = tester.getRect(find.text('Dismiss'));
        final download2 = tester.getRect(_downloadButton);
        expect(dismiss2.top, greaterThanOrEqualTo(msg2.bottom - 1.0));
        expect(download2.top, greaterThanOrEqualTo(msg2.bottom - 1.0));
      },
    );

    testWidgets(
      'renders reading credit line for engine, plugin, and combined',
      (tester) async {
        Future<void> pumpCredit(ReadingSource source, Locale locale) async {
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              theme: buildHilodyTheme(brightness: Brightness.dark),
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: LyricsCreditLine(readingSource: source, centered: false),
              ),
            ),
          );
        }

        await pumpCredit(
          const EngineReadingSource(engineVersion: 'on-device'),
          const Locale('vi'),
        );
        expect(find.text('Phiên âm trên máy'), findsOneWidget);

        await pumpCredit(
          const PluginReadingSource(
            installId: 'netease',
            pluginName: 'NetEase',
          ),
          const Locale('vi'),
        );
        expect(find.text('Phiên âm bởi NetEase'), findsOneWidget);

        await pumpCredit(
          const CombinedReadingSource(
            plugin: PluginReadingSource(
              installId: 'netease',
              pluginName: 'NetEase',
            ),
            engine: EngineReadingSource(engineVersion: 'on-device'),
          ),
          const Locale('vi'),
        );
        expect(find.text('Phiên âm bởi NetEase + Trên máy'), findsOneWidget);

        await pumpCredit(
          const EngineReadingSource(engineVersion: 'on-device'),
          const Locale('en'),
        );
        expect(find.text('Transliterated on device'), findsOneWidget);

        // Inline-only readings (T10) omit the credit line entirely.
        await pumpCredit(const InlineReadingSource(), const Locale('vi'));
        expect(find.textContaining('Phiên âm'), findsNothing);
        await pumpCredit(const InlineReadingSource(), const Locale('en'));
        expect(find.textContaining('Transliterated'), findsNothing);
      },
    );

    testWidgets(
      'PlainLyricsView and FullLyricsLines render inline readings at 200% scale',
      (tester) async {
        const inlineLyrics = Lyrics(
          lines: [LyricLine(Duration(seconds: 5), '夜空（よぞら）に光る')],
          synced: false,
          origin: LyricsOrigin.lrc,
        );
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            trackReadingOverrideProvider.overrideWith(
              (ref, id) => Stream.value(TrackReadingOverride.empty),
            ),
            dictionariesPublishedProvider.overrideWithValue(true),
            dictCatalogProvider.overrideWithValue(
              _RecordingDictCatalog(
                status: const DictDownloaded(sizeBytes: 100),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, app) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: app!,
              ),
              home: const Scaffold(
                body: Column(
                  children: [
                    Expanded(
                      child: PlainLyricsView(
                        lyrics: inlineLyrics,
                        lineSize: 25,
                        sidePadding: 24,
                        align: LyricsAlign.start,
                      ),
                    ),
                    Expanded(
                      child: FullLyricsLines(
                        lyrics: inlineLyrics,
                        stamps: false,
                        selectable: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        // Both views stripped the inline brackets and rendered ruby above 夜空,
        // without showing a "Transliterated ..." credit line for T10-only data.
        expect(find.text('よぞら'), findsNWidgets(2));
        expect(find.text('夜空（よぞら）に光る'), findsNothing);
        expect(find.textContaining('Transliterated'), findsNothing);
        expect(find.byType(LyricsCreditLine), findsNothing);
      },
    );

    testWidgets(
      'applies detected song script locale (ja, zh, ko) to lyric text and ruby',
      (tester) async {
        const zhLyrics = Lyrics(
          lines: [LyricLine(Duration.zero, _zhLine)],
          synced: false,
          origin: LyricsOrigin.lrc,
        );
        const koLyrics = Lyrics(
          lines: [LyricLine(Duration.zero, _koLine)],
          synced: false,
          origin: LyricsOrigin.lrc,
        );

        // 1. Japanese synced lyrics with ruby -> ja locale on base, ruby, and
        //    even after transliteration is turned off.
        final host = LyricsUiHost(
          lyrics: LyricsShown(_jaSynced()),
          line: 0,
          extra: [
            ..._deckOverrides,
            romanizerProvider.overrideWithValue(_MapRomanizer(_sampleMap)),
          ],
        );
        await host.pump(
          tester,
          const LyricsBody(surface: KLyricsSurface.screen),
          size: const Size(390, 844),
        );
        await tester.pumpAndSettle();

        expect(tester.widget<Text>(find.text('夜空')).locale, const Locale('ja'));
        expect(
          tester.widget<Text>(find.text('よぞら')).locale,
          const Locale('ja'),
        );

        await host.container.read(readingEnabledProvider.notifier).set(false);
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.text(_jaLine1)).locale,
          const Locale('ja'),
        );

        // 2. Chinese plain lyrics, Korean full lyrics, Japanese card & compact
        //    sung line all carry their detected script locale.
        await host.pump(
          tester,
          Column(
            children: [
              const Expanded(
                child: PlainLyricsView(
                  lyrics: zhLyrics,
                  lineSize: 25,
                  sidePadding: 24,
                  align: LyricsAlign.start,
                ),
              ),
              const Expanded(
                child: FullLyricsLines(
                  lyrics: koLyrics,
                  stamps: false,
                  selectable: false,
                ),
              ),
              _deck(),
              NowPlayingLyricLine(onOpenLyrics: () {}),
            ],
          ),
          size: const Size(390, 844),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<Text>(find.text(_zhLine)).locale,
          const Locale('zh'),
        );
        expect(
          tester.widget<Text>(find.text(_koLine)).locale,
          const Locale('ko'),
        );
        final jaTexts = tester.widgetList<Text>(find.text(_jaLine1)).toList();
        expect(jaTexts.length, 2);
        for (final t in jaTexts) {
          expect(t.locale, const Locale('ja'));
        }
      },
    );
  });
}
