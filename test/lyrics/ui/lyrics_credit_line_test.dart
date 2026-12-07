import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/lyrics.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:kanaru/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:kanaru/src/lyrics/state/translation/translation_credit_provider.dart';
import 'package:kanaru/src/lyrics/ui/plain_lyrics_view.dart';
import 'package:kanaru/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics_ui_host.dart';
import 'translation/translation_ui_host.dart';

const _online = OnlineLyricsRef(
  providerId: 'lrclib',
  providerName: 'LRCLIB',
  remoteId: 'r1',
  how: OnlineHow.auto,
);

/// [lines] of the song, from the plugin [from] (null: a local file).
Lyrics _lyrics({required bool synced, OnlineLyricsRef? from, int lines = 3}) =>
    Lyrics(
      lines: [
        for (var i = 0; i < lines; i++)
          LyricLine(
            synced ? Duration(seconds: i * 4) : Duration.zero,
            'Line $i',
          ),
      ],
      synced: synced,
      origin: from == null ? LyricsOrigin.tag : LyricsOrigin.online,
      online: from,
    );

Widget _view(Lyrics lyrics, {LyricsAlign align = LyricsAlign.start}) =>
    lyrics.synced
    ? SyncedLyricsView(
        lyrics: lyrics,
        lineSize: 25,
        sidePadding: 24,
        viewportHeight: 800,
        dim: LyricsDim.light,
        align: align,
        autoReturn: LyricsAutoReturn.off,
        trackId: trackOne,
      )
    : PlainLyricsView(
        lyrics: lyrics,
        lineSize: 25,
        sidePadding: 24,
        align: align,
        trackId: trackOne,
      );

const _credit = TranslationCredit(plugin: 'Gemini', target: 'vi');

void main() {
  Future<void> open(
    WidgetTester tester,
    Lyrics lyrics, {
    bool translated = false,
    TranslationCredit? credit,
    LyricsAlign align = LyricsAlign.start,
    double textScale = 1,
    Size size = const Size(400, 800),
  }) async {
    final host = LyricsUiHost(extra: translationOverrides());
    if (translated) await turnTranslationOn(host.container);
    host.container.read(viewBox.notifier).set(readyView(const {}));
    host.container.read(creditBox.notifier).set(credit);
    await host.pump(
      tester,
      _view(lyrics, align: align),
      textScale: textScale,
      size: size,
    );
  }

  for (final synced in [true, false]) {
    group(synced ? 'synced' : 'plain', () {
      testWidgets('online, no translation: the source only, none asked', (
        tester,
      ) async {
        await open(tester, _lyrics(synced: synced, from: _online));
        expect(find.text('Lyrics: LRCLIB'), findsOneWidget);
        expect(translationAsks, 0, reason: 'nothing translation started');
      });

      testWidgets('the playing source is credited like any online source', (
        tester,
      ) async {
        const own = OnlineLyricsRef(
          providerId: 'zing',
          providerName: 'ZingMP3',
          remoteId: 'v1',
          how: OnlineHow.auto,
          fromPlaying: true,
        );
        await open(tester, _lyrics(synced: synced, from: own));
        expect(find.text('Lyrics: ZingMP3'), findsOneWidget);
        expect(translationAsks, 0);
      });

      testWidgets('the playing source and a translation share the line', (
        tester,
      ) async {
        const own = OnlineLyricsRef(
          providerId: 'zing',
          providerName: 'ZingMP3',
          remoteId: 'v1',
          how: OnlineHow.auto,
          fromPlaying: true,
        );
        await open(
          tester,
          _lyrics(synced: synced, from: own),
          translated: true,
          credit: _credit,
        );
        expect(
          find.text('Lyrics: ZingMP3 · Translated by Gemini · Vietnamese'),
          findsOneWidget,
        );
      });

      testWidgets('online and translated: one line, both parts', (
        tester,
      ) async {
        await open(
          tester,
          _lyrics(synced: synced, from: _online),
          translated: true,
          credit: _credit,
        );
        expect(
          find.text('Lyrics: LRCLIB · Translated by Gemini · Vietnamese'),
          findsOneWidget,
        );
      });

      testWidgets('online, translation on but nothing translated yet', (
        tester,
      ) async {
        await open(
          tester,
          _lyrics(synced: synced, from: _online),
          translated: true,
        );
        expect(find.text('Lyrics: LRCLIB'), findsOneWidget);
      });

      testWidgets('local, no translation: no credit item at all', (
        tester,
      ) async {
        await open(tester, _lyrics(synced: synced));
        expect(find.textContaining('Lyrics:'), findsNothing);
        expect(find.textContaining('Translated'), findsNothing);
        expect(translationAsks, 0);
      });

      testWidgets('local and translated: translation only, no "Lyrics:"', (
        tester,
      ) async {
        await open(
          tester,
          _lyrics(synced: synced),
          translated: true,
          credit: _credit,
        );
        expect(find.text('Translated by Gemini · Vietnamese'), findsOneWidget);
        expect(find.textContaining('Lyrics:'), findsNothing);
      });

      testWidgets('one line of lyrics still has its credit', (tester) async {
        await open(tester, _lyrics(synced: synced, from: _online, lines: 1));
        expect(find.text('Line 0'), findsOneWidget);
        expect(find.text('Lyrics: LRCLIB'), findsOneWidget);
      });

      testWidgets('a long song: the credit is the last item', (tester) async {
        await open(tester, _lyrics(synced: synced, from: _online, lines: 300));
        expect(find.text('Lyrics: LRCLIB'), findsNothing);
        await tester.dragUntilVisible(
          find.text('Lyrics: LRCLIB'),
          find.byType(Scrollable).first,
          const Offset(0, -400),
          maxIteration: 400,
        );
        expect(find.text('Lyrics: LRCLIB'), findsOneWidget);
        expect(find.text('Line 299'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Lyrics: LRCLIB')).dy,
          greaterThan(tester.getTopLeft(find.text('Line 299')).dy),
        );
      });

      testWidgets('it follows the alignment', (tester) async {
        await open(
          tester,
          _lyrics(synced: synced, from: _online),
          align: LyricsAlign.center,
        );
        expect(
          tester.widget<Text>(find.text('Lyrics: LRCLIB')).textAlign,
          TextAlign.center,
        );
      });

      testWidgets('a long plugin name at 200 % text does not overflow', (
        tester,
      ) async {
        await open(
          tester,
          _lyrics(
            synced: synced,
            from: const OnlineLyricsRef(
              providerId: 'x',
              providerName:
                  'Một plugin lời có cái tên rất dài để thử xuống dòng',
              remoteId: 'r',
              how: OnlineHow.kept,
            ),
          ),
          translated: true,
          credit: _credit,
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
      });
    });
  }
}
