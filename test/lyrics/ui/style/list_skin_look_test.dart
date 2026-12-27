import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/resolved_lyrics_style_provider.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/style/code_ground.dart';
import 'package:hilody/src/lyrics/ui/style/list_look.dart';
import 'package:hilody/src/lyrics/ui/style/lyrics_style_look.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyric_playback.dart';
import '../lyrics_ui_host.dart';
import '../translation/translation_ui_host.dart';

const Color _black = Color(0xFF000000);
const Color _white = Color(0xFFFFFFFF);
const Color _comment = Color(0xFFB0B0FF);
const Color _accent = Color(0xFFFF4FB4);
const Color _line = Color(0xFF202060);

const LyricsListColours _night = (
  background: [0x000000],
  text: 0xFFFFFF,
  artist: null,
  function: null,
  code: null,
  comment: SkinRgbColor(0xB0B0FF),
  primary: SkinRgbColor(0xFF4FB4),
  line: 0x202060,
  pattern: null,
);

LyricsSpec _skin(LyricsList list) =>
    LyricsSpec(kind: LyricsSkinKind.list, list: list);

/// The lyrics screen with the list in [skin].
Future<LyricsUiHost> _screen(
  WidgetTester tester,
  LyricsSpec? skin, {
  Lyrics? lyrics,
  int line = 1,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  bool still = false,
  LyricPlayback? playback,
  String? translation,
  List<Override> extra = const [],
}) async {
  final shown = lyrics ?? syncedLyrics(5);
  final host = LyricsUiHost(
    lyrics: LyricsShown(shown),
    line: line,
    extra: [
      ...translationOverrides(),
      ...?playback?.overrides,
      if (playback == null)
        playbackPositionProvider.overrideWith((ref) => const Stream.empty()),
      trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
      resolvedLyricsStyleProvider.overrideWithValue(
        ResolvedLyricsStyle(LyricsStyle.list, skin: skin),
      ),
      ...extra,
    ],
  );
  await host.pump(
    tester,
    const LyricsBody(surface: KLyricsSurface.screen),
    brightness: brightness,
    textScale: textScale,
    disableAnimations: still,
  );
  await tester.pump();
  if (translation != null) {
    host.container
        .read(viewBox.notifier)
        .set(readyView({for (final l in shown.lines) l.text: translation}));
    await turnTranslationOn(host.container);
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
  return host;
}

Override _readings(Map<String, String> byText) =>
    lyricsReadingProvider.overrideWith(
      (ref, key) => AsyncData(
        LyricsReading(
          source: InlineReadingSource(),
          language: 'ja',
          byText: {
            for (final MapEntry(key: line, value: text) in byText.entries)
              line: LineReading(text: text),
          },
        ),
      ),
    );

/// The colour [text] is drawn in.
Color _colour(WidgetTester tester, String text) => tester
    .widget<RichText>(
      find
          .byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == text,
          )
          .first,
    )
    .text
    .style!
    .color!;

/// [colour] as seen on [ground].
double _reads(Color colour, Color ground) =>
    contrastRatio(Color.alphaBlend(colour, ground), ground);

Future<List<int>> _pixels(WidgetTester tester) async {
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  return (await tester.runAsync(() async {
    final image = await layer.toImage(const Rect.fromLTWH(0, 0, 1200, 2400));
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  }))!;
}

void main() {
  test('without a skin the list is the one plain look', () {
    expect(
      identical(
        lyricsStyleLook(LyricsStyle.list, const []),
        const ListLyricsLook(),
      ),
      isTrue,
    );
  });

  testWidgets('a list skin that says nothing paints the same pixels as the '
      'list, with and without times', (tester) async {
    for (final lyrics in [syncedLyrics(5), plainLyrics(5)]) {
      final shots = <List<int>>[];
      for (final skin in [null, _skin(const LyricsList())]) {
        await _screen(tester, skin, lyrics: lyrics, translation: 'Đi đi');
        shots.add(await _pixels(tester));
        await tester.pumpWidget(const SizedBox());
      }
      expect(shots[1], shots[0], reason: 'synced: ${lyrics.synced}');
    }
  });

  testWidgets('lyrics without times are written in the colours of the skin on '
      'its ground', (tester) async {
    await _screen(
      tester,
      _skin(const LyricsList(light: _night)),
      lyrics: plainLyrics(3),
      translation: 'Đi đi',
      extra: [
        _readings({'Plain 0': 'pu rein'}),
      ],
    );
    expect(find.byKey(codeGroundKey), findsOneWidget);
    expect(_colour(tester, 'Plain 0'), _white);
    expect(_colour(tester, 'Đi đi'), _comment);
    expect(_colour(tester, 'pu rein'), _comment);
    for (final text in ['Plain 0', 'Đi đi', 'pu rein']) {
      expect(_reads(_colour(tester, text), _black), greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('the ground carries the texture of the skin in its pattern '
      'colour, and none without one', (tester) async {
    for (final texture in [
      CodeTexture.halo,
      CodeTexture.scanlines,
      CodeTexture.dots,
    ]) {
      for (final pattern in [0x404040, null]) {
        await _screen(
          tester,
          _skin(
            LyricsList(
              texture: texture,
              light: (
                background: [0x000000],
                text: 0xFFFFFF,
                artist: null,
                function: null,
                code: null,
                comment: null,
                primary: null,
                line: null,
                pattern: pattern,
              ),
            ),
          ),
        );
        final painter =
            tester.widget<CustomPaint>(find.byKey(codeGroundKey)).painter!
                as CodeGroundPainter;
        expect(painter.texture, texture);
        expect(
          painter.pattern,
          pattern == null ? null : Color(0xFF000000 | pattern),
        );
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
