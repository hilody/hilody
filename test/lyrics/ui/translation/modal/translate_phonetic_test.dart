import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/lyrics/data/reading/reading_prefs_store.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/lyrics_choice_commands.dart';
import 'package:hilody/src/lyrics/state/reading/reading_prefs_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/translation/translation_credit_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/lyrics_settings_link.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/state/text_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../database/support/test_db.dart';
import '../../lyrics_ui_host.dart' show syncedLyrics;
import 'translate_modal_host.dart';

const _ja = '夜空に光る星';
const _zh = '月亮照亮小路';
const _ko = '별이 빛나는 밤';
const _romaji = 'yozora ni hikaru hoshi';
const _refused = 'Could not save transliteration choice';
const _reset = 'Use the default for this song';

class _Romanizer implements Romanizer {
  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async => ReadingBatch(
    lines: {for (final t in texts) t: const LineReading(text: _romaji)},
    usedDictionary: true,
  );
}

class _RefusingStore extends ReadingPrefsStore {
  _RefusingStore(super.db);

  @override
  Future<bool> update(
    TrackId id,
    TrackReadingOverride Function(TrackReadingOverride current) change, {
    required int now,
  }) async => false;
}

/// Refuses the first write only.
class _RefusingOnceStore extends ReadingPrefsStore {
  _RefusingOnceStore(super.db);

  var _refused = false;

  @override
  Future<bool> update(
    TrackId id,
    TrackReadingOverride Function(TrackReadingOverride current) change, {
    required int now,
  }) async {
    if (_refused) return super.update(id, change, now: now);
    _refused = true;
    return false;
  }
}

/// Holds every write until [gate] is completed.
class _SlowStore extends ReadingPrefsStore {
  _SlowStore(super.db);

  final gate = Completer<void>();
  var writes = 0;

  @override
  Future<bool> update(
    TrackId id,
    TrackReadingOverride Function(TrackReadingOverride current) change, {
    required int now,
  }) async {
    writes++;
    await gate.future;
    return super.update(id, change, now: now);
  }
}

class _UnreadStore extends ReadingPrefsStore {
  _UnreadStore(super.db);

  final never = StreamController<TrackReadingOverride>();

  @override
  Stream<TrackReadingOverride> watch(TrackId id) => never.stream;
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = openTestDb();
    final source = await addSource(db);
    final one = await addTrack(db, source, locator: 'one.flac');
    expect(TrackId(one), trackOne);
    await addTrack(db, source, locator: 'two.flac');
  });

  tearDown(() => db.close());

  TranslateHost host({
    String line = _ja,
    Lyrics? lyrics,
    ReadingPrefsStore? store,
  }) => TranslateHost(
    lyrics: lyrics ?? syncedLyrics(3, text: (_) => line),
    extra: [
      appDatabaseProvider.overrideWithValue(db),
      romanizerProvider.overrideWithValue(_Romanizer()),
      lyricsClockProvider.overrideWithValue(() => 4242),
      if (store != null) readingPrefsStoreProvider.overrideWithValue(store),
    ],
  );

  Future<List<TrackReadingPref>> rows() =>
      db.select(db.trackReadingPrefs).get();

  /// The switch of the transliteration row (the second one of the modal).
  Finder phoneticSwitch() => find.byType(KSwitch).at(1);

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

  group('block', () {
    testWidgets('is hidden for Latin lyrics', (tester) async {
      final h = host(line: 'Shape of you');
      await h.open(tester);
      expect(find.text('Transliteration'), findsNothing);
      expect(find.byType(KSwitch), findsOneWidget);
      await unmount(tester);
    });

    for (final (line, language, style) in [
      (_ja, 'Japanese', 'Furigana + Romaji'),
      (_zh, 'Chinese', 'Pinyin below the lyrics'),
      (_ko, 'Korean', 'Romaja below the lyrics'),
    ]) {
      testWidgets('shows $language lyrics never translated', (tester) async {
        final h = host(line: line);
        await h.open(tester);
        final l = lookupAppLocalizations(const Locale('en'));
        expect(find.text(l.lyricsTranslatePhoneticSection), findsOneWidget);
        expect(find.text(language), findsOneWidget);
        final expected = switch (line) {
          _ja => l.lyricsTranslatePhoneticBothShort,
          _zh => l.lyricsReadingPinyinUnder,
          _ => l.lyricsReadingRomaja,
        };
        expect(find.text(expected), findsOneWidget, reason: style);
        expect(find.text(l.lyricsTranslatePhoneticGlobal), findsOneWidget);
        // The two switches line up.
        expect(
          tester.getCenter(phoneticSwitch()).dx,
          tester.getCenter(find.byType(KSwitch).first).dx,
        );
        await unmount(tester);
      });
    }

    Future<void> tag(String language) => db.customStatement(
      'UPDATE tracks SET language = ?, language_detected = 0 WHERE id = 1',
      [language],
    );

    testWidgets('follows the track tag for Han-only lyrics', (tester) async {
      await tag('jpn');
      final h = host(line: _zh);
      await h.open(tester);
      expect(find.text('Japanese'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('is hidden for Cantonese without a plugin reading', (
      tester,
    ) async {
      await tag('yue');
      final h = host(line: _zh);
      await h.open(tester);
      // The tag, then this song's choice, are read before anything shows.
      await h.settle(tester);
      expect(find.text('Transliteration'), findsNothing);
      await unmount(tester);
    });

    testWidgets('offers no style for a Cantonese plugin reading', (
      tester,
    ) async {
      await tag('yue');
      final h = host(
        lyrics: Lyrics(
          lines: const [LyricLine(Duration.zero, _zh)],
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
              byText: const {_zh: LineReading(text: 'jyut6 loeng6')},
            ),
          ),
        ),
      );
      await h.open(tester);
      await h.settle(tester);
      final l = lookupAppLocalizations(const Locale('en'));
      expect(tester.widget<KSwitch>(phoneticSwitch()).value, isTrue);
      expect(find.text(l.lyricsReadingPinyinUnder), findsNothing);
      expect(
        tester.getCenter(phoneticSwitch()).dx,
        tester.getCenter(find.byType(KSwitch).first).dx,
      );
      await unmount(tester);
    });

    testWidgets('shows nothing until this song is read', (tester) async {
      final store = _UnreadStore(db);
      final h = host(store: store);
      await h.open(tester);
      expect(find.byType(KSwitch), findsOneWidget);
      expect(find.text('Japanese'), findsNothing);
      store.never.add(const TrackReadingOverride(enabled: false));
      await h.settle(tester);
      expect(tester.widget<KSwitch>(phoneticSwitch()).value, isFalse);
      await unmount(tester);
      unawaited(store.never.close());
    });

    testWidgets('off in Settings leaves one row that leads there', (
      tester,
    ) async {
      final h = host();
      await h.container.read(readingEnabledProvider.notifier).set(false);
      await h.open(tester);
      expect(find.byType(KSwitch), findsOneWidget);
      expect(find.text('Japanese'), findsNothing);
      await tap(tester, h, find.text('Transliteration is off'));
      expect(h.location, lyricsReadingSettingsLocation);
      await unmount(tester);
    });
  });

  testWidgets('off in Settings beats a song switched on, preview too', (
    tester,
  ) async {
    await ReadingPrefsStore(
      db,
    ).setOverride(trackOne, const TrackReadingOverride(enabled: true), now: 1);
    final h = host();
    await h.container.read(readingEnabledProvider.notifier).set(false);
    await h.open(tester);
    expect(find.text('Transliteration is off'), findsOneWidget);
    expect(find.text(_romaji), findsNothing);
    await unmount(tester);
  });

  group('switch', () {
    testWidgets('writes only its own part, for this song', (tester) async {
      final h = host();
      await h.open(tester);
      await tap(tester, h, phoneticSwitch());
      final row = (await rows()).single;
      expect(row.trackId, trackOne.value);
      expect(row.enabled, isFalse);
      expect(row.style, isNull);
      expect(row.source, isNull);
      expect(row.updatedAt, 4242);
      expect(tester.widget<KSwitch>(phoneticSwitch()).value, isFalse);
      // No source row while off, and the style button is dead.
      expect(find.text('Default for every song'), findsNothing);
      await tap(tester, h, find.text('Furigana + Romaji'));
      expect(find.text('Transliteration style'), findsNothing);
      await unmount(tester);
    });

    testWidgets('says it is for this song only', (tester) async {
      final h = host();
      await h.open(tester);
      expect(find.byTooltip('Language of the lyrics'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is Tooltip && w.message == 'Transliteration for this song',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<KSwitch>(phoneticSwitch()).semanticLabel,
        'Transliteration for this song',
      );
      await unmount(tester);
    });

    testWidgets('tapped twice before it redraws ends as it started', (
      tester,
    ) async {
      final h = host();
      await h.open(tester);
      await tester.ensureVisible(phoneticSwitch());
      await tester.pump();
      await tester.tap(phoneticSwitch());
      await tester.tap(phoneticSwitch());
      await h.settle(tester);
      expect((await rows()).single.enabled, isTrue);
      expect(tester.widget<KSwitch>(phoneticSwitch()).value, isTrue);
      await unmount(tester);
    });

    testWidgets('turns on a song whose style is off in Settings', (
      tester,
    ) async {
      final h = host();
      await h.container
          .read(readingJaStyleProvider.notifier)
          .set(JaReadingStyle.off);
      await h.open(tester);
      expect(tester.widget<KSwitch>(phoneticSwitch()).value, isFalse);
      await tap(tester, h, phoneticSwitch());
      expect(tester.widget<KSwitch>(phoneticSwitch()).value, isTrue);
      expect((await rows()).single.style, 'furiganaAndRomaji');
      await unmount(tester);
    });

    testWidgets('a refused write is said in the block', (tester) async {
      final h = host(store: _RefusingStore(db));
      await h.open(tester);
      await tap(tester, h, phoneticSwitch());
      expect(find.text(_refused), findsOneWidget);
      await unmount(tester);
    });
  });

  testWidgets('a later saved choice leaves no switch error behind', (
    tester,
  ) async {
    final h = host(store: _RefusingOnceStore(db));
    await h.open(tester);
    await tap(tester, h, phoneticSwitch());
    expect(find.text(_refused), findsOneWidget);
    await tap(tester, h, find.text('Furigana + Romaji'));
    await tap(tester, h, find.text('Furigana only'));
    expect(find.text(_refused), findsNothing);
    await unmount(tester);
  });

  group('style page', () {
    testWidgets('lists the styles, writes only the style, then resets', (
      tester,
    ) async {
      final h = host();
      await h.open(tester);
      await tap(tester, h, find.text('Furigana + Romaji'));
      expect(find.text('Transliteration style'), findsOneWidget);
      expect(find.text('No transliteration'), findsNothing);
      expect(find.text(_reset), findsNothing);
      expect(isSelectedRow(tester, 'Furigana only'), isFalse);

      await tap(tester, h, find.text('Furigana only'));
      expect(find.text('Transliteration style'), findsNothing);
      final row = (await rows()).single;
      expect(row.style, 'furiganaOnly');
      expect(row.enabled, isNull);
      expect(row.source, isNull);

      await tap(tester, h, find.text('Furigana'));
      expect(isSelectedRow(tester, 'Furigana only'), isTrue);
      expect(find.text('Back to Furigana and Romaji'), findsOneWidget);
      await tap(tester, h, find.text(_reset));
      expect(await rows(), isEmpty);
      await unmount(tester);
    });

    for (final (line, button, styles) in [
      (
        _zh,
        'Pinyin below lyrics',
        [
          'Pinyin below lyrics',
          'Pinyin above characters',
          'Above characters and below lyrics',
        ],
      ),
      (_ko, 'Romaja below lyrics', ['Romaja below lyrics']),
    ]) {
      testWidgets('lists only the styles of the song, $button', (tester) async {
        final h = host(line: line);
        await h.open(tester);
        await tap(tester, h, find.text(button));
        expect([
          for (final row in tester.widgetList<SelectionRow>(
            find.byType(SelectionRow),
          ))
            (row.title as Text).data,
        ], styles);
        await h.esc(tester);
        await unmount(tester);
      });
    }

    testWidgets('a refused write keeps the page and says so', (tester) async {
      final h = host(store: _RefusingStore(db));
      await h.open(tester);
      await tap(tester, h, find.text('Furigana + Romaji'));
      await tap(tester, h, find.text('Furigana only'));
      expect(find.text('Transliteration style'), findsOneWidget);
      expect(find.text(_refused), findsOneWidget);
      await unmount(tester);
    });
  });

  group('while a choice is being saved', () {
    testWidgets('a second pick is ignored', (tester) async {
      final store = _SlowStore(db);
      final h = host(store: store);
      await h.open(tester);
      await tap(tester, h, find.text('Furigana + Romaji'));
      await tap(tester, h, find.text('Furigana only'));
      await tap(tester, h, find.text('Romaji only'));
      expect(store.writes, 1);
      store.gate.complete();
      await h.settle(tester);
      expect((await rows()).single.style, 'furiganaOnly');
      await unmount(tester);
    });

    testWidgets('Esc closes only the page', (tester) async {
      final store = _SlowStore(db);
      final h = host(store: store);
      await h.open(tester);
      await tap(tester, h, find.text('Furigana + Romaji'));
      await tap(tester, h, find.text('Furigana only'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      // The page is still on its way out when the write ends.
      await tester.pump();
      store.gate.complete();
      await h.settle(tester);
      expect(find.text('Transliteration style'), findsNothing);
      expect(find.text('Translate lyrics'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('source page', () {
    testWidgets('marks the choice, writes only the source, then resets', (
      tester,
    ) async {
      final h = host();
      await h.open(tester);
      await tap(tester, h, find.text('Automatic'));
      expect(find.text('Transliteration source'), findsOneWidget);
      expect(isSelectedRow(tester, 'Automatic'), isTrue);
      expect(isSelectedRow(tester, 'On device only'), isFalse);
      expect(
        tester
            .widget<SelectionRow>(
              find.widgetWithText(SelectionRow, 'AI plugin'),
            )
            .enabled,
        isFalse,
      );

      await tap(tester, h, find.text('On device only'));
      final row = (await rows()).single;
      expect(row.source, 'onDeviceOnly');
      expect(row.enabled, isNull);
      expect(row.style, isNull);
      // The row names the song's source and, under it, the one of every song.
      expect(find.text('On device'), findsOneWidget);
      expect(find.text('This song only · default: Automatic'), findsOneWidget);

      await tap(tester, h, find.text('On device'));
      expect(isSelectedRow(tester, 'On device only'), isTrue);
      expect(find.text('Back to Automatic'), findsOneWidget);
      await tap(tester, h, find.text(_reset));
      expect(await rows(), isEmpty);
      await unmount(tester);
    });

    testWidgets('a refused write keeps the page and says so', (tester) async {
      final h = host(store: _RefusingStore(db));
      await h.open(tester);
      await tap(tester, h, find.text('Automatic'));
      await tap(tester, h, find.text('On device only'));
      expect(find.text('Transliteration source'), findsOneWidget);
      expect(find.text(_refused), findsOneWidget);
      await unmount(tester);
    });
  });

  testWidgets('a default of on device only is named short', (tester) async {
    final h = host();
    await h.container
        .read(readingSourceProvider.notifier)
        .set(ReadingSourceMode.onDeviceOnly);
    await h.open(tester);
    await tap(tester, h, find.text('On device'));
    await tap(tester, h, find.text('Automatic'));
    expect(find.text('This song only · default: On device'), findsOneWidget);
    await tap(tester, h, find.text('Automatic'));
    expect(find.text('Back to On device'), findsOneWidget);
    await h.esc(tester);
    await unmount(tester);
  });

  group('preview', () {
    testWidgets('shows the reading in the chosen style', (tester) async {
      final h = host();
      await h.open(tester);
      expect(find.text(_romaji), findsOneWidget);
      await tap(tester, h, find.text('Furigana + Romaji'));
      await tap(tester, h, find.text('Furigana only'));
      expect(find.text(_romaji), findsNothing);
      await unmount(tester);
    });

    testWidgets('drops the reading when the song is switched off', (
      tester,
    ) async {
      final h = host();
      await h.open(tester);
      expect(find.text(_romaji), findsOneWidget);
      await tap(tester, h, phoneticSwitch());
      expect(find.text(_romaji), findsNothing);
      await unmount(tester);
    });

    testWidgets('gives only the lyric text the song locale', (tester) async {
      final h = host();
      await h.open(tester);
      final line = find.textContaining(_ja);
      expect(tester.widget<Text>(line).locale, const Locale('ja'));
      expect(Localizations.localeOf(tester.element(line)), const Locale('en'));
      await unmount(tester);
    });
  });

  for (final (size, shell) in [
    (const Size(320, 640), 'mobile'),
    (const Size(1280, 800), 'desktop'),
  ]) {
    for (final locale in ['en', 'vi']) {
      testWidgets('fits at 200% text, $locale $shell', (tester) async {
        final h = host();
        // Both blocks on, with a translation shown, so ↻ is on its row.
        await h.turnOn();
        h.setView(
          const TranslationView(
            status: TranslationStatus.ready(),
            map: {_ja: 'Stars in the night sky'},
            installId: 'google',
          ),
        );
        h.setCredit(
          const TranslationCredit(plugin: 'Google Translate', target: 'vi'),
        );
        await h.open(tester, size: size, textScale: 2, locale: Locale(locale));
        expect(tester.takeException(), isNull);
        final l = lookupAppLocalizations(Locale(locale));
        for (final button in [
          l.lyricsTranslatePhoneticBothShort,
          l.lyricsReadingAuto,
        ]) {
          await tap(tester, h, find.text(button));
          expect(tester.takeException(), isNull);
          await h.esc(tester);
        }
        expect(tester.takeException(), isNull);
        await unmount(tester);
      });
    }
  }
}
