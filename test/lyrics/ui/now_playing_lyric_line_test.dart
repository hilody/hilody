import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/ui/lyrics_gap_mark.dart';
import 'package:hilody/src/lyrics/ui/lyrics_spinner.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics_spinner_finders.dart';
import 'lyrics_ui_host.dart';
import 'online/online_ui_overrides.dart';

const _above = Key('above');
const _below = Key('below');

/// The line between two blocks, as on the page.
Widget _page() => Padding(
  padding: const EdgeInsets.all(32),
  child: Column(
    children: [
      const SizedBox(key: _above, height: 100),
      NowPlayingLyricLine(onOpenLyrics: () {}),
      const SizedBox(key: _below, height: 20),
    ],
  ),
);

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(NowPlayingLyricLine)).height;

int _rowsOf(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.text(text), matching: find.byType(RichText)),
  );
  final scale = paragraph.textScaler.scale(18) / 18;
  return (paragraph.size.height / (24 * scale)).round();
}

Lyrics _one(String text) => syncedLyrics(1, text: (_) => text);

const _arabic = 'أهلا وسهلا بك في هذه الأغنية';
const _japanese = '夜の街に灯りがひとつ';
final _long = 'And every time the radio is playing ' * 6;

/// Every kind of row of the block.
final _states = <(String, TrackLyrics)>[
  ('short', LyricsShown(_one('Short'))),
  ('long', LyricsShown(_one(_long))),
  ('Japanese', LyricsShown(_one(_japanese))),
  ('Arabic', LyricsShown(_one(_arabic))),
  ('gap', LyricsShown(_one(''))),
  ('plain', LyricsShown(plainLyrics(3))),
  ('loading', const LyricsLoading()),
  ('searching', const LyricsSearching(1)),
  ('not found', const LyricsNotFound(asked: 1, off: 0)),
  ('sources off', const LyricsNotFound(asked: 0, off: 1)),
  ('automatic search off', const LyricsNone()),
  ('cannot search', const LyricsNone(reason: LyricsNoneReason.notSearchable)),
  for (final reason in LookupFailReason.values)
    ('failed ${reason.name}', LyricsLookupFailed(reason: reason, asked: 1)),
  ('paused', LyricsLookupPaused(DateTime(2030, 1, 1, 21, 5))),
  ('no source', const LyricsNoSource()),
  ('instrumental', LyricsInstrumental(onlineLyrics().online!)),
  ('off', const LyricsOff(null)),
];

void main() {
  testWidgets('Hide has its own spoken button and never opens lyrics', (
    tester,
  ) async {
    final host = LyricsUiHost(lyrics: const LyricsOff(null));
    var opened = 0;
    await host.pump(tester, NowPlayingLyricLine(onOpenLyrics: () => opened++));
    for (final label in [
      'Lyrics · Lyrics are off for this song. Turn on',
      'Hide lyrics until the next song',
    ]) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(isButton: true, hasTapAction: true),
      );
    }
    await tester.tap(find.text('Hide'));
    await tester.pump();
    expect(opened, 0);
    expect(find.text('Show again'), findsOneWidget);
  });

  setUpAll(() async {
    // The test font is as wide as it is tall: load the real face.
    final loader = FontLoader('Nunito');
    for (final face in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Nunito-$face.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  for (final (scale, height) in [
    (0.85, 74.8),
    (1.0, 88.0),
    (1.3, 114.4),
    (2.0, 176.0),
  ]) {
    for (final (brightness, language) in [
      (Brightness.light, 'vi'),
      (Brightness.dark, 'en'),
    ]) {
      testWidgets('every row is $height high at text ×$scale, '
          '${brightness.name}, $language', (tester) async {
        final host = LyricsUiHost(line: 0);
        await host.pump(
          tester,
          Builder(
            builder: (context) => Localizations.override(
              context: context,
              locale: Locale(language),
              delegates: const [AppLocalizations.delegate],
              child: _page(),
            ),
          ),
          size: const Size(360, 800),
          textScale: scale,
          brightness: brightness,
        );
        final below = tester.getTopLeft(find.byKey(_below));
        for (final (name, lyrics) in _states) {
          host.setLyrics(lyrics);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          final hideable =
              lyrics is! LyricsLoading &&
              !(lyrics is LyricsShown && lyrics.lyrics.synced);
          expect(
            find.text(language == 'vi' ? 'Ẩn' : 'Hide'),
            hideable ? findsOneWidget : findsNothing,
            reason: name,
          );
          expect(_height(tester), closeTo(height, 0.01), reason: name);
          expect(tester.getTopLeft(find.byKey(_below)), below, reason: name);
          expect(tester.takeException(), isNull, reason: name);
        }
      });
    }
  }

  testWidgets('a line alone takes up to two rows, then "…"', (tester) async {
    final host = LyricsUiHost(lyrics: LyricsShown(_one('Short')), line: 0);
    await host.pump(tester, _page());
    expect(_rowsOf(tester, 'Short'), 1);
    host.setLyrics(LyricsShown(_one(_long)));
    await tester.pump();
    expect(_rowsOf(tester, _long), 2);
    final text = tester.widget<Text>(find.text(_long));
    expect(text.overflow, TextOverflow.ellipsis);
    expect(
      (text.style!.fontSize, text.style!.fontWeight),
      (18, FontWeight.w700),
    );
  });

  testWidgets('it stays centred and 18 whatever the lyrics settings say', (
    tester,
  ) async {
    final host = LyricsUiHost(lyrics: LyricsShown(_one('Short')), line: 0);
    await host.container
        .read(lyricsFontScaleProvider.notifier)
        .set(LyricsFontScale.values.last);
    await host.container
        .read(lyricsAlignProvider.notifier)
        .set(LyricsAlign.start);
    await host.pump(tester, _page());
    expect(tester.widget<Text>(find.text('Short')).style!.fontSize, 18);
    expect(tester.widget<Text>(find.text('Short')).textAlign, TextAlign.center);
    expect(
      tester.getCenter(find.text('Short')),
      tester.getCenter(find.byType(NowPlayingLyricLine)),
    );
  });

  testWidgets('each text is laid out in its own direction', (tester) async {
    final host = LyricsUiHost(lyrics: LyricsShown(_one(_arabic)), line: 0);
    await host.pump(tester, _page());
    TextDirection? direction(String text) =>
        tester.widget<Text>(find.text(text)).textDirection;
    expect(direction(_arabic), TextDirection.rtl);
    host.setLyrics(LyricsShown(_one('Short')));
    await tester.pump();
    expect(direction('Short'), TextDirection.ltr);
  });

  testWidgets('it follows the song; empty but a button before the first '
      'line; notes in a gap', (tester) async {
    final lyrics = syncedLyrics(3, text: (i) => i == 1 ? '' : 'Line $i');
    final host = LyricsUiHost(lyrics: LyricsShown(lyrics));
    var opened = 0;
    await host.pump(tester, NowPlayingLyricLine(onOpenLyrics: () => opened++));
    expect(find.byType(Text), findsNothing);
    expect(find.byType(LyricsGapMark), findsNothing);
    await tester.tap(find.byType(NowPlayingLyricLine));
    expect(opened, 1);

    host.setLine(0);
    await tester.pump();
    expect(find.text('Line 0'), findsOneWidget);
    host.setLine(1);
    await tester.pump();
    expect(find.text('Line 0'), findsNothing);
    expect(
      tester.widget<LyricsGapMark>(find.byType(LyricsGapMark)).active,
      isTrue,
    );
    host.setLine(2);
    await tester.pump();
    expect(find.text('Line 2'), findsOneWidget);
    expect(find.byType(LyricsGapMark), findsNothing);
  });

  testWidgets('the line is primary where it reads on the ground, else '
      'onSurface', (tester) async {
    final scheme = buildHilodyTheme(brightness: Brightness.light).colorScheme;
    Color color() => tester.widget<Text>(find.text('Short')).style!.color!;
    final host = LyricsUiHost(lyrics: LyricsShown(_one('Short')), line: 0);
    await host.pump(tester, _page());
    expect(color(), scheme.primary);
    await host.pump(
      tester,
      CoverTintBackground(palette: null, base: scheme.primary, child: _page()),
    );
    expect(color(), scheme.onSurface);
  });

  double opacity(WidgetTester tester, String text) => tester
      .widgetList<Opacity>(
        find.ancestor(of: find.text(text), matching: find.byType(Opacity)),
      )
      .fold(1, (all, o) => all * o.opacity);

  testWidgets('a new line fades in', (tester) async {
    final host = LyricsUiHost(lyrics: LyricsShown(syncedLyrics(3)), line: 0);
    await host.pump(tester, _page());
    await tester.pump(const Duration(milliseconds: 300));
    final place = tester.getRect(find.text('Line 0'));
    host.setLine(1);
    await tester.pump();
    expect(opacity(tester, 'Line 1'), 0);
    // It does not slide.
    expect(tester.getRect(find.text('Line 1')).top, place.top);
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(tester, 'Line 1'), inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 150));
    expect(opacity(tester, 'Line 1'), 1);
  });

  testWidgets('animations off: a new line is there at once', (tester) async {
    final host = LyricsUiHost(lyrics: LyricsShown(syncedLyrics(3)), line: 0);
    await host.pump(tester, _page(), disableAnimations: true);
    host.setLine(1);
    await tester.pump();
    expect(opacity(tester, 'Line 1'), 1);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets(
    'plain lyrics show the sentence above both actions in place of the preview',
    (tester) async {
      final host = LyricsUiHost(lyrics: LyricsShown(plainLyrics(4)));
      await host.pump(tester, _page());
      expect(find.textContaining('Plain '), findsNothing);
      double y(String text) => tester.getCenter(find.text(text)).dy;
      expect(y('Lyrics don’t follow the song'), lessThan(y('Show all')));
      expect(y('Hide'), y('Show all'));
      expect(
        tester.getCenter(find.text('Hide')).dx,
        greaterThan(tester.getCenter(find.text('Show all')).dx),
      );
    },
  );

  testWidgets('searching turns a ring; a still arc with animations off', (
    tester,
  ) async {
    final host = LyricsUiHost(lyrics: const LyricsSearching(1));
    await host.pump(tester, _page(), disableAnimations: true);
    expect(find.byType(LyricsSpinner), findsOneWidget);
    await expectStill(tester);
  });

  testWidgets('a narrow window cuts the sentence, never the action', (
    tester,
  ) async {
    final host = LyricsUiHost(lyrics: const LyricsNoSource());
    await host.pump(tester, _page(), size: const Size(360, 800), textScale: 2);
    final action = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Install'),
        matching: find.byType(RichText),
      ),
    );
    expect(action.didExceedMaxLines, isFalse);
    expect(
      tester.getRect(find.text('Install')).right,
      lessThanOrEqualTo(360 - 32),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('held down the block dims and keeps its size', (tester) async {
    final host = LyricsUiHost(lyrics: LyricsShown(_one('Short')), line: 0);
    await host.pump(tester, _page());
    double opacity() => tester
        .widget<Opacity>(
          find
              .descendant(
                of: find.byType(KPressDim),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    final rect = tester.getRect(find.text('Short'));
    expect(opacity(), 1);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(NowPlayingLyricLine)),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(opacity(), 0.6);
    expect(tester.getRect(find.text('Short')), rect);
    await g.cancel();
    await tester.pump();
    expect(opacity(), 1);
  });

  testWidgets('without a lyrics screen to open the block is inert', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final host = LyricsUiHost(lyrics: LyricsShown(_one('Short')), line: 0);
    await host.pump(tester, const NowPlayingLyricLine(onOpenLyrics: null));
    expect(
      tester.getSemantics(find.byType(NowPlayingLyricLine)),
      isSemantics(isButton: true, isEnabled: false, hasTapAction: false),
    );
    handle.dispose();
  });

  testWidgets('a screen reader hears one button that does not change with '
      'the line', (tester) async {
    final handle = tester.ensureSemantics();
    final host = LyricsUiHost(lyrics: LyricsShown(syncedLyrics(3)), line: 0);
    await host.pump(tester, _page());
    final block = find.byType(NowPlayingLyricLine);
    final matcher = isSemantics(
      label: 'Lyrics',
      isButton: true,
      isLiveRegion: false,
      hasTapAction: true,
      onTapHint: 'Open the lyrics screen',
    );
    expect(tester.getSemantics(block), matcher);
    host.setLine(1);
    await tester.pump();
    expect(tester.getSemantics(block), matcher);
    handle.dispose();
  });

  testWidgets('10 000 lines: a new line rebuilds only the block\'s inside', (
    tester,
  ) async {
    final host = LyricsUiHost(
      lyrics: LyricsShown(syncedLyrics(10000)),
      line: 9000,
    );
    await host.pump(tester, _page(), disableAnimations: true);
    expect(find.byType(Text), findsOneWidget);
    final rebuilt = <Type>[];
    debugOnRebuildDirtyWidget = (element, _) {
      // Riverpod's own scope is rebuilt to flush a change of the fakes.
      final type = element.widget.runtimeType;
      if (!'$type'.endsWith('UncontrolledProviderScope')) rebuilt.add(type);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    // The same index again, as after a position tick.
    host.setLine(9000);
    await tester.pump();
    expect(rebuilt, isEmpty);
    host.setLine(9001);
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(find.text('Line 9001'), findsOneWidget);
    expect(rebuilt, isNotEmpty);
    expect(rebuilt, isNot(contains(NowPlayingLyricLine)));
    expect(rebuilt, isNot(contains(Padding)));
  });
}
