import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/resolved_lyrics_style_provider.dart';
import 'package:hilody/src/lyrics/ui/deck_ground.dart';
import 'package:hilody/src/lyrics/ui/deck_plain.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/ui/deck_words.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/style/bounce_ball.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_state.dart';
import 'package:hilody/src/lyrics/ui/style/chat_row.dart';
import 'package:hilody/src/lyrics/ui/style/code_ground.dart';
import 'package:hilody/src/lyrics/ui/style/code_row.dart';
import 'package:hilody/src/lyrics/ui/style/list_look.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_skin_art.dart';
import 'package:hilody/src/lyrics/ui/style/scene_layer.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_list.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/lyrics/ui/translation/translated_line_text.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/deck_lyrics_page.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'lyric_playback.dart';
import 'lyrics_ui_host.dart';
import 'translation/translation_ui_host.dart';
import '../support/viet_code_skin.dart';

const double _foot = 24;

const Key _shotKey = ValueKey('deck-page-shot');

/// The pixels of the page as painted.
Future<Uint8List> _shot(WidgetTester tester) async {
  final render = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shotKey),
  );
  return (await tester.runAsync(() async {
    final image = await render.toImage();
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  }))!;
}

final _vietCode = ResolvedLyricsStyle(LyricsStyle.list, skin: vietCodeSkin);

const _paper = 0x1A0C2E;

/// A code skin with a ground of its own.
final _code = ResolvedLyricsStyle(
  LyricsStyle.list,
  skin: LyricsSpec(
    kind: LyricsSkinKind.list,
    list: LyricsList(
      reveal: LyricsReveal.type,
      statement: codeStatement,
      comment: codeComment,
      numbers: true,
      activeLine: CodeActiveLine.band,
      light: (
        background: [_paper],
        text: 0xFFFFFF,
        artist: null,
        function: null,
        code: null,
        comment: null,
        primary: null,
        line: null,
        pattern: null,
      ),
    ),
  ),
);

class _NoSkins extends InstalledLyricsSkinsSourceNotifier {
  @override
  AsyncValue<List<InstalledLyricsSkinRecord>> build() => const AsyncData([]);
}

/// The lyrics page of the deck, [height] tall above the foot.
Future<LyricsUiHost> _page(
  WidgetTester tester, {
  required ResolvedLyricsStyle resolved,
  TrackLyrics? lyrics,
  double height = 144,
  int line = 1,
  double foot = _foot,
  String? translation,
  LyricPlayback? playback,
  List<Override> extra = const [],
  bool still = false,
  Color? ground,
  double textScale = 1,

  /// The page comes in when this turns true, and nothing is pumped after.
  ValueNotifier<bool>? comesIn,
}) async {
  final shown = lyrics ?? LyricsShown(syncedLyrics(6));
  final host = LyricsUiHost(
    lyrics: shown,
    line: line,
    extra: <Override>[
      ...translationOverrides(target: 'vi'),
      ...?playback?.overrides,
      if (playback == null)
        playbackPositionProvider.overrideWith((ref) => const Stream.empty()),
      resolvedLyricsStyleProvider.overrideWithValue(resolved),
      installedLyricsSkinsSourceProvider.overrideWith(_NoSkins.new),
      ...extra,
    ],
  );
  final playing = PlayingLyrics(
    entryId: 1,
    trackId: const TrackId(1),
    lyrics: shown,
  );
  final page = DeckLyricsPage(
    label: 'Lyrics',
    playing: playing,
    state: NowPlayingLyricState.of(AppLocalizationsEn(), playing),
    visible: true,
    onOpen: null,
  );
  final page0 = Align(
    alignment: Alignment.topLeft,
    child: RepaintBoundary(
      key: _shotKey,
      child: SizedBox(
        width: 360,
        height: height + foot,
        child: Builder(
          builder: (context) => page.build(context, (
            size: Size(360, height + foot),
            foot: foot,
            line: height <= 46,
            moves: const AlwaysStoppedAnimation(0),
          )),
        ),
      ),
    ),
  );
  final shownPage = ground == null
      ? page0
      : CoverTintBackground(palette: [ground, ground], child: page0);
  await host.pump(
    tester,
    comesIn == null
        ? shownPage
        : ValueListenableBuilder(
            valueListenable: comesIn,
            builder: (context, shown, _) =>
                shown ? shownPage : const SizedBox.shrink(),
          ),
    disableAnimations: still,
    textScale: textScale,
  );
  if (comesIn != null) return host;
  await tester.pump();
  if (translation != null) {
    host.container
        .read(viewBox.notifier)
        .set(
          readyView({
            for (final l in (shown as LyricsShown).lyrics.lines)
              l.text: translation,
          }),
        );
    await turnTranslationOn(host.container);
    await tester.pump();
    await tester.pump();
  }
  // The row is measured, then stood on its place.
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  expect(tester.takeException(), isNull);
  return host;
}

const _chat = ResolvedLyricsStyle(LyricsStyle.chat);

const _scene = ResolvedLyricsStyle(
  LyricsStyle.list,
  skin: LyricsSpec(
    kind: LyricsSkinKind.list,
    scene: (
      rest: 'assets/r.png',
      played: 'assets/p.png',
      tileHeight: 300,
      restTint: null,
    ),
  ),
);

/// Lines of [rows] rows or so each, "Line 0 ...", in one stanza.
Lyrics _long(int rows, {bool timed = false}) => Lyrics(
  lines: [
    for (var i = 0; i < 8; i++)
      () {
        final text = 'Line $i${' word' * (rows == 1 ? 0 : rows * 2)}';
        return LyricLine(
          Duration(seconds: 4 * i),
          text,
          words: timed
              ? [
                  LyricWord(
                    Duration(seconds: 4 * i),
                    Duration(seconds: 4 * i + 3),
                    0,
                    text.length,
                  ),
                ]
              : const [],
        );
      }(),
  ],
  synced: true,
  origin: LyricsOrigin.lrc,
);

const _bouncing = ResolvedLyricsStyle(
  LyricsStyle.list,
  skin: LyricsSpec(
    kind: LyricsSkinKind.list,
    list: LyricsList(
      reveal: LyricsReveal.bounce,
      light: (
        background: [_paper],
        text: 0xFFFFFF,
        artist: null,
        function: null,
        code: null,
        comment: null,
        primary: SkinRgbColor(0xFF4FB4),
        line: null,
        pattern: null,
      ),
    ),
  ),
);

/// Three lines 4 s apart of [text], its words 600 ms apart from [first] on.
LyricsShown _words(String text, {int first = 0}) => LyricsShown(
  Lyrics(
    lines: [
      for (var i = 0; i < 3; i++)
        LyricLine(
          Duration(seconds: 4 * i),
          text,
          words: [
            for (final (k, word)
                in ' '.allMatches('$text ').map((space) => space.start).indexed)
              LyricWord(
                Duration(milliseconds: 4000 * i + first + 600 * k),
                Duration(milliseconds: 4000 * i + first + 600 * k + 300),
                text.lastIndexOf(' ', word - 1) + 1,
                word,
              ),
          ],
        ),
    ],
    synced: true,
    origin: LyricsOrigin.lrc,
  ),
);

/// The box of the pixels of the ball's colour on the page.
Future<Rect?> _ballOn(WidgetTester tester, {int colour = 0xFF4FB4}) async {
  final pixels = await _shot(tester);
  final width = tester.getSize(find.byKey(_shotKey)).width.round();
  Rect? found;
  for (var at = 0; at < pixels.length; at += 4) {
    if (pixels[at] != colour >> 16 ||
        pixels[at + 1] != (colour >> 8 & 0xFF) ||
        pixels[at + 2] != (colour & 0xFF)) {
      continue;
    }
    final pixel = Rect.fromLTWH(
      (at ~/ 4 % width).toDouble(),
      (at ~/ 4 ~/ width).toDouble(),
      1,
      1,
    );
    found = found?.expandToInclude(pixel) ?? pixel;
  }
  return found;
}

/// Where the letters [from] to [to] of the sung line stand on the page.
Rect _sungWord(WidgetTester tester, int from, int to) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find
        .descendant(
          of: find.byType(KTextSweep).first,
          matching: find.byType(RichText),
        )
        .first,
  );
  final box = paragraph
      .getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to))
      .first
      .toRect();
  return MatrixUtils.transformRect(
    paragraph.getTransformTo(tester.renderObject(find.byKey(_shotKey))),
    box,
  );
}

/// The page of a bouncing skin with the song standing at [ms].
Future<LyricPlayback> _ballAt(
  WidgetTester tester,
  int ms, {
  required LyricsShown lyrics,
  double textScale = 1,
}) async {
  final playback = LyricPlayback();
  await _page(
    tester,
    resolved: _bouncing,
    lyrics: lyrics,
    playback: playback,
    textScale: textScale,
  );
  playback.report(ms);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  return playback;
}

Rect _bubble(WidgetTester tester, String start) => tester.getRect(
  find.ancestor(
    of: find.textContaining(start, findRichText: true),
    matching: find.byKey(chatBubbleKey),
  ),
);

void main() {
  testWidgets('a ball bounces over the sung words of the deck, in a taller '
      'row', (tester) async {
    await _ballAt(tester, 4600, lyrics: _words('aa bb cc'));
    final ball = (await _ballOn(tester))!;
    final word = _sungWord(tester, 3, 5);
    expect(ball.center.dx, closeTo(word.center.dx, 2));
    expect(ball.bottom, lessThan(word.center.dy));
    expect(tester.getSize(find.byType(KTextSweep).first).height, 36);
    // A word lights whole on its touch, not by its letters.
    final sweep = tester.widget<KTextSweep>(find.byType(KTextSweep).first);
    expect([
      for (final s in sweep.spans) s.end - s.start,
    ], everyElement(Duration.zero));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('animations off leave the deck without a ball, its words still '
      'taking their turn', (tester) async {
    final playback = LyricPlayback();
    await _page(
      tester,
      resolved: _bouncing,
      lyrics: _words('aa bb cc'),
      playback: playback,
      still: true,
    );
    playback.report(4600);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(await _ballOn(tester), isNull);
    final sweep = tester.widget<KTextSweep>(find.byType(KTextSweep).first);
    expect(sweep.position!.value, const Duration(milliseconds: 4600));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the ball of the deck clears the ground of the word being sung', (
    tester,
  ) async {
    const yellow = 0xFFD54A;
    await _page(
      tester,
      resolved: ResolvedLyricsStyle(
        LyricsStyle.list,
        skin: LyricsSpec(
          kind: LyricsSkinKind.list,
          list: LyricsList(
            reveal: LyricsReveal.bounce,
            light: _bouncing.skin!.list!.light,
            activeWord: (
              color: null,
              mark: LyricsWordMark.pill,
              markColor: const SkinRgbColor(yellow),
            ),
          ),
        ),
      ),
      lyrics: _words('aa bb cc'),
      playback: LyricPlayback()..report(4600),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    final ball = (await _ballOn(tester))!;
    final ground = (await _ballOn(tester, colour: yellow))!;
    expect(ball.bottom, lessThan(ground.top));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the room over a bouncing line is taken from that of its words', (
    tester,
  ) async {
    final bare = ResolvedLyricsStyle(
      LyricsStyle.list,
      skin: const LyricsSpec(
        kind: LyricsSkinKind.list,
        list: LyricsList(reveal: LyricsReveal.bounce),
      ),
    );
    const text = 'aaaaaa bbbbbb cccccc dddddd eeeeee ffffff';
    for (var height = 96.0; height <= 150; height += 6) {
      final host = await _page(
        tester,
        resolved: bare,
        lyrics: _words(text),
        height: height,
      );
      host.container.read(viewBox.notifier).set(readyView({text: 'Đi'}));
      await turnTranslationOn(host.container);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.getRect(find.byType(BounceBall)).bottom -
            tester.getTopLeft(find.byKey(_shotKey)).dy,
        lessThanOrEqualTo(height),
        reason: '$height',
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('on a page with one row of words the ball waits for the next to '
      'roll in, not flying down to what is under them', (tester) async {
    const text = 'aaaaaa bbbbbb cccccc dddddd';
    final playback = LyricPlayback();
    final host = await _page(
      tester,
      resolved: _bouncing,
      lyrics: _words(text),
      playback: playback,
      height: 90,
    );
    host.container.read(viewBox.notifier).set(readyView({text: 'Đi'}));
    await turnTranslationOn(host.container);
    await tester.pump();
    Future<Rect> at(int ms) async {
      playback.report(ms);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      return (await _ballOn(tester))!;
    }

    // Standing on the last word of the only row in sight.
    final stands = await at(4700);
    expect(stands.bottom, lessThan(_sungWord(tester, 7, 13).center.dy));
    for (final ms in [5100, 5199]) {
      final ball = await at(ms);
      expect(ball.center.dx, closeTo(stands.center.dx, 1), reason: '$ms');
      expect(ball.center.dy, closeTo(stands.center.dy, 1), reason: '$ms');
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the room over a bouncing line counts that over the ground of '
      'the skin', (tester) async {
    final bare = ResolvedLyricsStyle(
      LyricsStyle.list,
      skin: const LyricsSpec(
        kind: LyricsSkinKind.list,
        list: LyricsList(reveal: LyricsReveal.bounce),
      ),
    );
    for (final (resolved, room) in [(_bouncing, 1.0), (bare, 9.0)]) {
      await _page(tester, resolved: resolved, lyrics: _words('aa bb cc'));
      // The ground of the skin already stands clear over the words, which
      // start a pixel into their row.
      expect(
        tester.getTopLeft(find.byType(KTextSweep).first).dy -
            tester.getTopLeft(find.byType(BounceBall)).dy,
        room,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the ball of the deck fades out as the next line comes, the '
      'clock running past the last word', (tester) async {
    // The last word ends at 5500; the next line starts at 8000.
    final playback = await _ballAt(tester, 5400, lyrics: _words('aa bb cc'));
    playback.playing.value = true;
    await tester.pump();
    for (var at = 5433; at < 5600; at += 33) {
      playback.report(at);
      await tester.pump(const Duration(milliseconds: 33));
    }
    // By itself from here on.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    final sweep = tester.widget<KTextSweep>(find.byType(KTextSweep).first);
    expect(
      sweep.position!.value,
      greaterThan(const Duration(milliseconds: 5600)),
    );
    for (final (ms, shown) in [(7800, true), (7940, false), (8100, false)]) {
      playback.playing.value = false;
      await tester.pump();
      playback.report(ms);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(await _ballOn(tester) != null, shown, reason: '$ms');
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nothing falls on the deck: the ball comes on the first word', (
    tester,
  ) async {
    final playback = await _ballAt(
      tester,
      4250,
      lyrics: _words('aa bb cc', first: 500),
    );
    expect(await _ballOn(tester), isNull);
    playback.report(4700);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(await _ballOn(tester), isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a long line of the deck rolls the word landed on to the top, '
      'and the ball follows the words paused', (tester) async {
    // Two words a row, three rows.
    final lyrics = _words('aaaaaa bbbbbb cccccc dddddd eeeeee ffffff');
    final playback = await _ballAt(tester, 4000, lyrics: lyrics);
    final top = _sungWord(tester, 0, 6).top;
    playback.report(5200);
    // Paused: the rows roll for 300 ms with no tick of the clock.
    for (var i = 0; i < 32; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final word = _sungWord(tester, 14, 20);
    expect(word.top, closeTo(top, 1));
    final ball = (await _ballOn(tester))!;
    expect(ball.center.dx, closeTo(word.center.dx, 2));
    // Above the rows, and whole: they are cut, the ball is not.
    expect(ball.bottom, lessThan(word.top + 1));
    expect(ball.height, greaterThanOrEqualTo(5));
    // Whole in the air too, over rows that have rolled.
    playback.report(5550);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final flying = (await _ballOn(tester))!;
    expect(flying.top, lessThan(ball.top - 3));
    expect(flying.height, closeTo(ball.height, 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('large text, or a translation in the place of the words, has no '
      'ball', (tester) async {
    await _ballAt(tester, 4600, lyrics: _words('aa bb cc'), textScale: 1.6);
    expect(await _ballOn(tester), isNull);
    await tester.pumpWidget(const SizedBox());

    for (final replace in [false, true]) {
      final playback = LyricPlayback();
      final host = await _page(
        tester,
        resolved: _bouncing,
        lyrics: _words('aa bb cc'),
        playback: playback,
        height: 220,
      );
      host.container.read(viewBox.notifier).set(readyView({'aa bb cc': 'Đi'}));
      await turnTranslationOn(host.container, replace: replace);
      await tester.pump();
      playback.report(4600);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(await _ballOn(tester) == null, replace, reason: '$replace');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a plain list skin sets the words of the deck in its font', (
    tester,
  ) async {
    await _page(
      tester,
      resolved: const ResolvedLyricsStyle(
        LyricsStyle.list,
        skin: LyricsSpec(
          kind: LyricsSkinKind.list,
          font: LyricsSkinFont.serif,
          list: LyricsList(),
        ),
      ),
    );
    final words = tester.widget<RichText>(
      find
          .descendant(
            of: find.byType(DeckWords),
            matching: find.byType(RichText),
          )
          .first,
    );
    expect(words.text.style!.fontFamily, 'serif');
  });

  testWidgets('words on a ground of a skin keep clear of its top', (
    tester,
  ) async {
    const grounded = LyricsSpec(
      kind: LyricsSkinKind.list,
      list: LyricsList(
        light: (
          background: [_paper],
          text: 0xFFFFFF,
          artist: null,
          function: null,
          code: null,
          comment: null,
          primary: null,
          line: null,
          pattern: null,
        ),
      ),
    );
    Future<double> room(
      LyricsSpec skin,
      Type words, {
      TrackLyrics? lyrics,
      double height = 144,
    }) async {
      await _page(
        tester,
        resolved: ResolvedLyricsStyle(LyricsStyle.list, skin: skin),
        lyrics: lyrics,
        height: height,
      );
      final top =
          tester.getTopLeft(find.byType(words)).dy -
          tester.getTopLeft(find.byKey(_shotKey)).dy;
      await tester.pumpWidget(const SizedBox());
      return top;
    }

    final plain = LyricsShown(
      Lyrics(
        lines: syncedLyrics(3).lines,
        synced: false,
        origin: LyricsOrigin.lrc,
      ),
    );
    expect(await room(grounded, DeckWords), 12);
    expect(await room(grounded, DeckWords, height: 70), 4);
    expect(await room(grounded, DeckPlain, lyrics: plain), 12);
    const bare = LyricsSpec(kind: LyricsSkinKind.list, list: LyricsList());
    expect(await room(bare, DeckWords), 0);
  });

  testWidgets('lines low on the deck keep to the left whatever the skin '
      'says', (tester) async {
    await _page(
      tester,
      resolved: const ResolvedLyricsStyle(
        LyricsStyle.route,
        skin: LyricsSpec(
          kind: LyricsSkinKind.route,
          align: LyricsSkinAlign.center,
        ),
      ),
    );
    expect(
      tester.widget<SyncedLyricsView>(find.byType(SyncedLyricsView)).align,
      LyricsAlign.style,
    );
  });

  for (final resolved in [
    _chat,
    const ResolvedLyricsStyle(LyricsStyle.route),
    _scene,
    _code,
  ]) {
    final name = resolved.skin?.kind.name ?? resolved.style.name;
    final code = identical(resolved, _code);
    for (final height in [79.0, 87.0, 141.0]) {
      for (final foot in [0.0, 24.0, 48.0]) {
        for (final rows in [1, 3, 10]) {
          for (final (translated, timed) in [
            (false, false),
            (true, false),
            (false, true),
            (true, true),
          ]) {
            testWidgets('$name $height high, foot $foot, $rows rows, '
                'translated $translated, timed $timed: the words end above the '
                'fade and no row over them is cut', (tester) async {
              final playback = LyricPlayback();
              addTearDown(playback.dispose);
              playback.report(17500);
              await _page(
                tester,
                resolved: resolved,
                lyrics: LyricsShown(_long(rows, timed: timed)),
                line: 4,
                height: height,
                foot: foot,
                translation: translated ? 'Dịch${' dài' * rows * 3}' : null,
                playback: playback,
              );
              final low = height < 120;
              // Rows of code on a ground do not fade.
              final top = code ? 12.0 : (low ? 4.0 : 8.0);
              final words = tester.getRect(
                find.ancestor(
                  of: find.textContaining('Line 4'),
                  matching: find.byType(KRollRows),
                ),
              );
              expect(
                words.bottom,
                lessThanOrEqualTo(height - (code ? 6 : 14) + .5),
              );
              expect(words.top, greaterThanOrEqualTo(top - .5));
              for (final line in find.byType(LyricsLine).evaluate()) {
                if ((line.widget as LyricsLine).index == 4) continue;
                final box = line.renderObject! as RenderBox;
                final at = box.localToGlobal(Offset.zero) & box.size;
                expect(
                  at.bottom <= top + .5 || at.top >= top - .5,
                  isTrue,
                  reason: 'cut at the top: $at',
                );
              }
            });
          }
        }
      }
    }
  }

  // A count under the words is not part of what the row is stood on.
  for (final style in [LyricsStyle.chat, LyricsStyle.route]) {
    for (final height in [87.0, 141.0]) {
      for (final rows in [1, 3, 10]) {
        for (final translated in [false, true]) {
          testWidgets('${style.name} $height high, $rows rows, translated '
              '$translated: the first line of a stanza sung again is not cut', (
            tester,
          ) async {
            final verse = [
              for (var i = 0; i < 2; i++)
                'Same $i${' word' * (rows == 1 ? 0 : rows * 2)}',
            ];
            await _page(
              tester,
              resolved: ResolvedLyricsStyle(style),
              lyrics: LyricsShown(
                Lyrics(
                  lines: [
                    for (final (i, text) in [...verse, '', ...verse].indexed)
                      LyricLine(Duration(seconds: 8 * i), text),
                  ],
                  synced: true,
                  origin: LyricsOrigin.lrc,
                ),
              ),
              line: 3,
              height: height,
              translation: translated ? 'Dịch${' dài' * rows * 3}' : null,
            );
            final words = tester.getRect(
              find.descendant(
                of: find.byWidgetPredicate(
                  (w) => w is LyricsLine && w.index == 3,
                ),
                matching: find.byType(KRollRows),
              ),
            );
            expect(
              words.top,
              greaterThanOrEqualTo((height < 120 ? 4 : 8) - .5),
            );
            expect(words.bottom, lessThanOrEqualTo(height - 14 + .5));
            for (final note in [
              AppLocalizationsEn().lyricsChatAgain(2),
              AppLocalizationsEn().lyricsRouteAgain(2),
            ]) {
              expect(find.text(note, skipOffstage: false), findsNothing);
            }
          });
        }
      }
    }
  }

  testWidgets('one sung line at most stands over the one being sung', (
    tester,
  ) async {
    for (final resolved in [
      _chat,
      const ResolvedLyricsStyle(LyricsStyle.route),
      _scene,
      _vietCode,
    ]) {
      await tester.pumpWidget(const SizedBox());
      await _page(
        tester,
        resolved: resolved,
        lyrics: LyricsShown(syncedLyrics(12)),
        line: 6,
        height: 400,
      );
      final seen = [
        for (final e in find.byType(LyricsLine).evaluate())
          if ((e.widget as LyricsLine).index < 6)
            if (tester.getRect(find.byWidget(e.widget)).bottom > 8.5)
              (e.widget as LyricsLine).index,
      ];
      expect(seen, [5], reason: '${resolved.style}');
    }
  });

  testWidgets('a view built far into the song is not drawn before it stands '
      'on its line', (tester) async {
    final comesIn = ValueNotifier(false);
    addTearDown(comesIn.dispose);
    await _page(
      tester,
      resolved: _chat,
      lyrics: LyricsShown(syncedLyrics(40)),
      line: 30,
      comesIn: comesIn,
    );
    comesIn.value = true;
    for (var frame = 1; frame <= 3; frame++) {
      await tester.pump();
      final shown = tester
          .widgetList<Opacity>(
            find.ancestor(
              of: find.byType(SyncedLyricsList),
              matching: find.byType(Opacity),
            ),
          )
          .fold(1.0, (all, veil) => all * veil.opacity);
      if (frame == 3) expect(shown, 1);
      if (shown > 0) {
        final line = find.byWidgetPredicate(
          (w) => w is LyricsLine && w.index == 30,
        );
        expect(line, findsOneWidget, reason: 'drawn at frame $frame');
        expect(
          tester.getRect(line).top,
          inInclusiveRange(0, 144),
          reason: 'frame $frame',
        );
      }
    }
  });

  testWidgets('rows of code with readings are all one height', (tester) async {
    final text = '夜空の下で' * 8;
    await _page(
      tester,
      resolved: _vietCode,
      lyrics: LyricsShown(
        Lyrics(
          lines: [LyricLine(Duration.zero, text)],
          synced: true,
          origin: LyricsOrigin.lrc,
        ),
      ),
      line: 0,
      extra: [
        lyricsReadingProvider.overrideWith(
          (ref, key) => AsyncData(
            LyricsReading(
              source: InlineReadingSource(),
              language: 'ja',
              byText: {
                text: const LineReading(
                  ruby: [RubySpan(start: 0, end: 2, text: 'よぞら')],
                ),
              },
            ),
          ),
        ),
      ],
    );
    final words = find.byType(KRubyText);
    final rows = tester.widget<KRollText>(
      find.ancestor(of: words, matching: find.byType(KRollText)),
    );
    final height = tester.getSize(words).height;
    expect(height, greaterThan(2 * rows.row));
    expect(height % rows.row, moreOrLessEquals(0, epsilon: .01));
  });

  testWidgets('the seconds of a stretch are as large as a skin\'s face looks', (
    tester,
  ) async {
    await _page(
      tester,
      resolved: const ResolvedLyricsStyle(
        LyricsStyle.route,
        skin: LyricsSpec(
          kind: LyricsSkinKind.route,
          font: LyricsSkinFont.vt323,
        ),
      ),
      lyrics: LyricsShown(
        Lyrics(
          lines: const [
            LyricLine(Duration.zero, 'A'),
            LyricLine(Duration(seconds: 8), ''),
            LyricLine(Duration(seconds: 20), 'B'),
          ],
          synced: true,
          origin: LyricsOrigin.lrc,
        ),
      ),
      line: 1,
    );
    final seconds = tester.widget<Text>(
      find.text(AppLocalizationsEn().lyricsChatGapLeft(12)),
    );
    expect(seconds.style!.fontSize, greaterThanOrEqualTo(14 * 1.28));
  });

  testWidgets('a scene behind a dialog page shows the slice its preview does', (
    tester,
  ) async {
    await _page(
      tester,
      resolved: const ResolvedLyricsStyle(
        LyricsStyle.dialog,
        skin: LyricsSpec(
          kind: LyricsSkinKind.dialog,
          dialog: LyricsDialog(
            scene: [
              (
                image: 'assets/s.png',
                darkImage: null,
                drift: 0,
                pixelated: false,
              ),
            ],
          ),
        ),
      ),
    );
    expect(
      tester.widget<DialogSkinScene>(find.byKey(deckGroundKey)).fromTop,
      dialogSliceAbove,
    );
  });

  testWidgets('a train line stretch is lower on the deck', (tester) async {
    final song = Lyrics(
      lines: [
        for (final (second, text) in [
          (0, 'A'),
          (4, 'B'),
          (8, ''),
          (20, 'A'),
          (24, 'B'),
        ])
          LyricLine(Duration(seconds: second), text),
      ],
      synced: true,
      origin: LyricsOrigin.lrc,
    );
    await _page(
      tester,
      resolved: const ResolvedLyricsStyle(LyricsStyle.route),
      lyrics: LyricsShown(song),
      line: 2,
      height: 87,
    );
    expect(
      tester
          .getSize(
            find.byWidgetPredicate((w) => w is LyricsLine && w.index == 2),
          )
          .height,
      56,
    );
  });

  testWidgets('a low chat row holds one row of words and one of the '
      'translation', (tester) async {
    await _page(
      tester,
      resolved: _chat,
      lyrics: LyricsShown(_long(10)),
      height: 87,
      translation: 'Dịch${' dài' * 30}',
    );
    final rows = find.descendant(
      of: find.ancestor(
        of: find.textContaining('Line 1'),
        matching: find.byKey(chatBubbleKey),
      ),
      matching: find.byType(KRollRows),
    );
    // 23 of words, 2, 20 of translation.
    expect(tester.getSize(rows).height, 45);
  });

  testWidgets('a long wait for the first line has a bubble of its own, and the '
      'first line is not one off', (tester) async {
    final song = Lyrics(
      lines: const [
        LyricLine(Duration(seconds: 30), 'First'),
        LyricLine(Duration(seconds: 34), 'Second'),
      ],
      synced: true,
      origin: LyricsOrigin.lrc,
    );
    final host = await _page(
      tester,
      resolved: _chat,
      lyrics: LyricsShown(song),
      line: -1,
    );
    expect(find.byType(ChatGapContent), findsOneWidget);
    host.setLine(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    final first = _bubble(tester, 'First');
    expect(first.bottom - 10, lessThanOrEqualTo(144 - 14 + .5));
    expect(first.top, greaterThanOrEqualTo(0));
    expect(_bubble(tester, 'Second').top, greaterThan(first.bottom - .5));
  });

  testWidgets('on the deck the translation stays in the bubble, and nothing '
      'there takes a touch or a button', (tester) async {
    final host = await _page(tester, resolved: _chat, translation: 'Dịch');
    await host.container.read(lyricsChatReplyProvider.notifier).set(true);
    await tester.pump();
    expect(find.byKey(chatReplyKey), findsNothing);
    expect(find.byType(KLocateButton), findsNothing);
    expect(find.byType(ShaderMask), findsNothing);
    expect(find.byType(KGroundFade), findsOneWidget);
    await tester.drag(
      find.byType(SyncedLyricsView),
      const Offset(0, -60),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(host.player.seekTargets, isEmpty);
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .userScrollDirection,
      ScrollDirection.idle,
    );
  });

  testWidgets('a right to left chat line stands at the right', (tester) async {
    await _page(
      tester,
      resolved: _chat,
      lyrics: LyricsShown(syncedLyrics(4, text: (i) => 'مرحبا $i')),
    );
    // The margin, the picture, the gap and the padding of the bubble.
    expect(tester.getRect(find.text('مرحبا 1')).right, closeTo(360 - 82, 2));
  });

  testWidgets(
    'a short stretch takes no room in a low scene, and lyrics without '
    'times keep its pictures',
    (tester) async {
      final song = Lyrics(
        lines: const [
          LyricLine(Duration.zero, 'A'),
          LyricLine(Duration(seconds: 4), ''),
          LyricLine(Duration(seconds: 5), 'B'),
        ],
        synced: true,
        origin: LyricsOrigin.lrc,
      );
      await _page(tester, resolved: _scene, lyrics: LyricsShown(song), line: 2);
      expect(
        tester
            .getSize(
              find.byWidgetPredicate((w) => w is LyricsLine && w.index == 1),
            )
            .height,
        0,
      );
      await tester.pumpWidget(const SizedBox());
      await _page(
        tester,
        resolved: _scene,
        lyrics: LyricsShown(plainLyrics(4)),
      );
      expect(find.byType(LyricsSceneLayer), findsOneWidget);
    },
  );

  testWidgets('a long line of code follows its caret, a whole row at a time', (
    tester,
  ) async {
    final playback = LyricPlayback();
    addTearDown(playback.dispose);
    final parts = [for (var i = 0; i < 24; i++) 'word$i'];
    var from = 0;
    final words = <LyricWord>[];
    for (final (i, part) in parts.indexed) {
      words.add(
        LyricWord(
          Duration(seconds: i),
          Duration(seconds: i + 1),
          from,
          from + part.length,
        ),
      );
      from += part.length + 1;
    }
    final song = Lyrics(
      lines: [LyricLine(Duration.zero, parts.join(' '), words: words)],
      synced: true,
      origin: LyricsOrigin.lrc,
    );
    playback
      ..playing.value = true
      ..report(0);
    await _page(
      tester,
      resolved: _code,
      lyrics: LyricsShown(song),
      line: 0,
      playback: playback,
    );
    final paragraph = find.textContaining('word23', findRichText: true);
    final rows = find.byType(KRollRows);
    expect(
      tester.getRect(paragraph).bottom,
      greaterThan(tester.getRect(rows).bottom),
    );
    final before = tester.getRect(paragraph).top;
    playback.report(23500);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.getRect(paragraph).top, lessThan(before));
    playback.playing.value = false;
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('code without times is numbered from one and stands still', (
    tester,
  ) async {
    await _page(tester, resolved: _code, lyrics: LyricsShown(plainLyrics(3)));
    expect(find.byType(CodeRow), findsNWidgets(3));
    expect(find.text('1'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  // A skin's face is set as large as it looks, on rows of the same height.
  for (final (style, font, scale) in [
    (LyricsStyle.route, LyricsSkinFont.vt323, 1.28),
    (LyricsStyle.chat, LyricsSkinFont.alegreya, 1.1),
    (LyricsStyle.chat, LyricsSkinFont.itim, 1.06),
    (LyricsStyle.route, LyricsSkinFont.jetbrainsMono, .88),
  ]) {
    testWidgets('${font.name} on the deck: sizes times $scale, rows as high, '
        'the app size for a script it lacks, and no faked bold', (
      tester,
    ) async {
      for (final (height, lyrics, translated) in [
        (43.0, LyricsShown(syncedLyrics(4)), 'Dịch'),
        (144.0, LyricsShown(syncedLyrics(4)), 'Dịch'),
        (144.0, LyricsShown(syncedLyrics(4)), '訳文'),
        (144.0, LyricsShown(plainLyrics(4)), 'Dịch'),
        (43.0, LyricsShown(syncedLyrics(4, text: (i) => '夜明け$i')), 'Dịch'),
        (144.0, LyricsShown(syncedLyrics(4, text: (i) => '夜明け$i')), 'Dịch'),
        (144.0, LyricsShown(plainLyrics(4, text: (i) => '夜明け$i')), 'Dịch'),
      ]) {
        final line = lyrics.lyrics.lines[1].text;
        Future<(TextStyle, TextStyle, double)> drawn(
          LyricsSkinFont face,
        ) async {
          await _page(
            tester,
            resolved: ResolvedLyricsStyle(
              style,
              skin: LyricsSpec(
                kind: style == LyricsStyle.chat
                    ? LyricsSkinKind.chat
                    : LyricsSkinKind.route,
                font: face,
              ),
            ),
            lyrics: lyrics,
            height: height,
            translation: translated,
          );
          Finder shown(String text) =>
              find.textContaining(text, findRichText: true).first;
          TextStyle of(String text) =>
              tester.renderObject<RenderParagraph>(shown(text)).text.style!;
          // The rows it rolls in; lyrics without times stand still.
          final rows = find.ancestor(
            of: shown(line),
            matching: find.byType(KRollRows),
          );
          final high = tester
              .getSize(rows.evaluate().isEmpty ? shown(line) : rows.first)
              .height;
          // Every rolling text of a sized face says which face it is.
          for (final text in tester.widgetList<KRollText>(
            find.byType(KRollText),
          )) {
            if (text.size != 0) {
              expect(text.family, of(line).fontFamily);
            }
          }
          final result = (of(line), of(translated), high);
          await tester.pumpWidget(const SizedBox());
          return result;
        }

        final (plain, plainAdded, plainHigh) = await drawn(LyricsSkinFont.sans);
        final (faced, added, high) = await drawn(font);
        final k = line.startsWith('夜') ? 1 : scale;
        final reason = '$line in $height, ${lyrics.lyrics.synced}';
        expect(
          faced.fontSize,
          moreOrLessEquals(plain.fontSize! * k, epsilon: .01),
          reason: reason,
        );
        expect(high, moreOrLessEquals(plainHigh, epsilon: 1), reason: reason);
        if (lyrics.lyrics.synced) {
          // The translation grows by its own letters, not those of the words.
          final grown = translated == 'Dịch' ? scale : 1;
          expect(
            added.fontSize,
            moreOrLessEquals(plainAdded.fontSize! * grown, epsilon: .01),
            reason: reason,
          );
        }
        if (translated == 'Dịch' &&
            (font == LyricsSkinFont.vt323 || font == LyricsSkinFont.itim)) {
          expect(added.fontWeight, FontWeight.w400, reason: reason);
        }
      }
    });
  }

  testWidgets('the fade of a low scene leaves its pictures clear', (
    tester,
  ) async {
    await _page(tester, resolved: _scene);
    expect(tester.getRect(find.byType(KGroundFade)).right, 360 - 96);
    await tester.pumpWidget(const SizedBox());
    await _page(tester, resolved: _chat);
    expect(tester.getRect(find.byType(KGroundFade)).right, 360);
  });

  testWidgets('a sung line of code is in the ink of the page', (tester) async {
    await _page(tester, resolved: _vietCode, line: 4, height: 400);
    final row = find.byWidgetPredicate(
      (w) => w is LyricsLine && w.index == 3,
      skipOffstage: false,
    );
    final words = find.descendant(
      of: row,
      matching: find.textContaining('Line 3', findRichText: true),
      skipOffstage: false,
    );
    expect(
      tester.renderObject<RenderParagraph>(words.first).text.style!.color,
      Theme.of(tester.element(words.first)).colorScheme.onSurface,
    );
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.descendant(
              of: row,
              matching: find.byType(AnimatedOpacity),
              skipOffstage: false,
            ),
          )
          .opacity,
      .9,
    );
  });

  testWidgets('a long line without word times rolls to its end in its time, '
      'and the one sung rests on its last rows', (tester) async {
    final playback = LyricPlayback();
    addTearDown(playback.dispose);
    playback
      ..playing.value = true
      ..report(16000);
    final host = await _page(
      tester,
      resolved: _chat,
      lyrics: LyricsShown(_long(10)),
      line: 4,
      playback: playback,
    );
    // The words of line [i] against the window they roll in.
    ({Rect words, Rect window}) line(int i) {
      final words = find.textContaining(
        'Line $i',
        findRichText: true,
        skipOffstage: false,
      );
      return (
        words: tester.getRect(words),
        window: tester.getRect(
          find.ancestor(
            of: words,
            matching: find.byType(KRollRows, skipOffstage: false),
          ),
        ),
      );
    }

    final start = line(4);
    expect(start.words.bottom, greaterThan(start.window.bottom + 20));
    // The last reports stop a second short of the next line: the clock goes
    // that far by itself.
    for (final at in [19000, 19040, 19080]) {
      playback.report(at);
      await tester.pump(const Duration(milliseconds: 40));
    }
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final end = line(4);
    expect(end.words.bottom, moreOrLessEquals(end.window.bottom, epsilon: 4));

    // Sung before its time ran out: its last rows all the same.
    playback.report(16000);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    host.setLine(5);
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final sung = line(4);
    expect(sung.words.bottom, moreOrLessEquals(sung.window.bottom, epsilon: 4));
    expect(sung.words.top, lessThan(sung.window.top - 20));
    playback.playing.value = false;
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the ground of a dialog skin reaches the edges of the screen', (
    tester,
  ) async {
    await _page(
      tester,
      resolved: const ResolvedLyricsStyle(
        LyricsStyle.dialog,
        skin: LyricsSpec(kind: LyricsSkinKind.dialog, dialog: LyricsDialog()),
      ),
    );
    final box = find.byKey(deckGroundKey);
    expect(tester.getRect(box), const Rect.fromLTWH(0, 0, 360, 144 + _foot));
    expect(
      tester
          .widget<ClipRRect>(
            find.ancestor(of: box, matching: find.byType(ClipRRect)).first,
          )
          .borderRadius,
      deckGroundCorners,
    );
  });

  final ground = find.byKey(codeGroundKey);

  for (final height in [43.0, 144.0]) {
    testWidgets('the ground of a skin reaches the edges of the screen under a '
        'page of $height, its top corners round', (tester) async {
      await _page(tester, resolved: _code, height: height);
      expect(tester.getRect(ground), Rect.fromLTWH(0, 0, 360, height + _foot));
      final clip = tester.widget<ClipRRect>(
        find.ancestor(of: ground, matching: find.byType(ClipRRect)).first,
      );
      expect(
        clip.borderRadius,
        const BorderRadius.vertical(top: Radius.circular(24)),
      );
      // Words on it are not faded into the colours of the page.
      expect(
        KPageGround.coveredOf(tester.element(find.byType(RichText).first)),
        isTrue,
      );
    });
  }

  testWidgets('lyrics without times stand on the ground of the skin too', (
    tester,
  ) async {
    await _page(tester, resolved: _code, lyrics: LyricsShown(plainLyrics(4)));
    expect(ground, findsOneWidget);
  });

  testWidgets('no ground while the lyrics are looked for', (tester) async {
    await _page(tester, resolved: _code, lyrics: const LyricsLoading());
    expect(ground, findsNothing);
  });

  group('a list skin on the deck', () {
    ResolvedLyricsStyle listed(LyricsList list, {SkinColor? primary}) =>
        ResolvedLyricsStyle(
          LyricsStyle.list,
          skin: LyricsSpec(
            kind: LyricsSkinKind.list,
            primary: primary,
            list: list,
          ),
        );
    // White words on black would leave room to spare; a mid grey does not.
    LyricsListColours ground(int text) => (
      background: [0x000000],
      text: text,
      artist: null,
      function: null,
      code: null,
      comment: SkinRgbColor(0x9090FF),
      primary: SkinRgbColor(0xFF4FB4),
      line: null,
      pattern: null,
    );
    TextStyle style(WidgetTester tester, String text) => tester
        .widget<RichText>(
          find
              .byWidgetPredicate(
                (w) => w is RichText && w.text.toPlainText() == text,
              )
              .first,
        )
        .text
        .style!;
    double reads(Color colour, Color under) =>
        contrastRatio(Color.alphaBlend(colour, under), under);
    final timed = LyricsShown(
      Lyrics(
        lines: [
          for (var i = 0; i < 4; i++)
            LyricLine(
              Duration(seconds: i * 4),
              'Line $i',
              words: [
                LyricWord(
                  Duration(seconds: i * 4),
                  Duration(seconds: i * 4 + 3),
                  0,
                  6,
                ),
              ],
            ),
        ],
        synced: true,
        origin: LyricsOrigin.tag,
      ),
    );

    testWidgets('one that says nothing paints the same pixels as the list, '
        'with and without times', (tester) async {
      for (final lyrics in [null, LyricsShown(plainLyrics(6))]) {
        final shots = <Uint8List>[];
        for (final resolved in [
          const ResolvedLyricsStyle(LyricsStyle.list),
          listed(const LyricsList()),
        ]) {
          await _page(
            tester,
            resolved: resolved,
            lyrics: lyrics,
            height: 200,
            translation: 'Đi đi',
          );
          shots.add(await _shot(tester));
          await tester.pumpWidget(const SizedBox());
        }
        expect(shots[1], shots[0], reason: '$lyrics');
      }
    });

    testWidgets('the sung line is of the colour of the words on the skin '
        'ground, the translation of its comment, and no bar is drawn', (
      tester,
    ) async {
      await _page(
        tester,
        resolved: listed(
          LyricsList(light: ground(0x909090), activeLine: CodeActiveLine.band),
        ),
        lyrics: timed,
        height: 220,
        translation: 'Đi đi',
      );
      expect(style(tester, 'Line 1').color, const Color(0xFF909090));
      expect(style(tester, 'Đi đi').color, const Color(0xFF9090FF));
      final sweep = tester.widget<KTextSweep>(find.byType(KTextSweep).first);
      expect(
        reads(
          const Color(0xFF909090).withValues(alpha: sweep.unsung),
          const Color(0xFF000000),
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(find.byKey(lyricsLineFillKey), findsNothing);
      expect(
        tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byType(DeckWords),
                matching: find.byType(DecoratedBox),
              ),
            )
            .map((b) => b.decoration)
            .whereType<BoxDecoration>()
            .where((d) => d.color != null || d.border != null),
        isEmpty,
      );
    });

    testWidgets('lines without times take the comment colour under them', (
      tester,
    ) async {
      await _page(
        tester,
        resolved: listed(LyricsList(light: ground(0xFFFFFF))),
        lyrics: LyricsShown(plainLyrics(6)),
        height: 220,
        translation: 'Đi đi',
      );
      expect(style(tester, 'Plain 0').color, const Color(0xFFFFFFFF));
      expect(style(tester, 'Đi đi').color, const Color(0xFF9090FF));
    });

    testWidgets('a primary alone colours the sung line, held to what reads '
        'sung or not, over the app ground', (tester) async {
      await _page(
        tester,
        resolved: listed(
          const LyricsList(),
          primary: const SkinRgbColor(0xFFE000),
        ),
        lyrics: timed,
      );
      final colour = style(tester, 'Line 1').color!;
      final surface = Theme.of(tester.element(find.byType(DeckWords)))
          .colorScheme
          .surface;
      final sweep = tester.widget<KTextSweep>(find.byType(KTextSweep).first);
      expect(reads(colour, surface), greaterThanOrEqualTo(4.5));
      expect(
        reads(colour.withValues(alpha: sweep.unsung), surface),
        greaterThanOrEqualTo(4.5),
      );
      // Still the yellow, moved towards the words, not the app's accent.
      expect(colour.r, greaterThan(colour.b));
      expect(find.byKey(codeGroundKey), findsNothing);
    });

    testWidgets('the lines after the sung one read 3 to 1 on the ground', (
      tester,
    ) async {
      const white = Color(0xFFFFFFFF);
      await _page(
        tester,
        resolved: listed(
          const LyricsList(
            light: (
              background: [0xFFFFFF],
              text: 0x767676,
              artist: null,
              function: null,
              code: null,
              comment: null,
              primary: null,
              line: null,
              pattern: null,
            ),
          ),
        ),
        height: 220,
      );
      for (final next in ['Line 2', 'Line 3', 'Line 4']) {
        expect(
          reads(style(tester, next).color!, white),
          greaterThanOrEqualTo(3),
        );
      }
    });

    testWidgets('readings above the words take the comment colour', (
      tester,
    ) async {
      await _page(
        tester,
        resolved: listed(LyricsList(light: ground(0x909090))),
        lyrics: LyricsShown(
          Lyrics(
            lines: [LyricLine(Duration.zero, '夜空の下で')],
            synced: true,
            origin: LyricsOrigin.lrc,
          ),
        ),
        line: 0,
        height: 220,
        extra: [
          lyricsReadingProvider.overrideWith(
            (ref, key) => AsyncData(
              LyricsReading(
                source: InlineReadingSource(),
                language: 'ja',
                byText: {
                  '夜空の下で': const LineReading(
                    ruby: [RubySpan(start: 0, end: 2, text: 'よぞら')],
                  ),
                },
              ),
            ),
          ),
        ],
      );
      expect(
        tester.widget<KRubyText>(find.byType(KRubyText)).rubyColor,
        const Color(0xFF9090FF),
      );
    });

    testWidgets('with animations off the word being sung still changes', (
      tester,
    ) async {
      for (final marked in [true, false]) {
        final playback = LyricPlayback();
        await _page(
          tester,
          resolved: listed(
            LyricsList(
              activeWord: marked
                  ? (color: null, mark: LyricsWordMark.pill, markColor: null)
                  : null,
            ),
          ),
          lyrics: timed,
          height: 220,
          playback: playback,
          still: true,
        );
        final sweeps = find.byType(KTextSweep);
        if (!marked) {
          expect(
            tester.widgetList<KTextSweep>(sweeps).map((s) => s.position),
            everyElement(isNull),
          );
          continue;
        }
        final sweep = tester.widget<KTextSweep>(sweeps.first);
        expect([for (final s in sweep.spans) s.end == s.start], [true]);
        expect(sweep.mark, isNotNull);
        playback.report(5000);
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          sweep.position!.value,
          greaterThanOrEqualTo(const Duration(seconds: 5)),
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('with animations off the words of a bouncing skin still take '
        'their turn', (tester) async {
      final playback = LyricPlayback();
      await _page(
        tester,
        resolved: listed(const LyricsList(reveal: LyricsReveal.bounce)),
        lyrics: timed,
        height: 220,
        playback: playback,
        still: true,
      );
      final sweep = tester.widget<KTextSweep>(find.byType(KTextSweep).first);
      playback.report(5000);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        sweep.position!.value,
        greaterThanOrEqualTo(const Duration(seconds: 5)),
      );
    });

    testWidgets('a mark over the ground of the app is held to the colours of '
        'the page', (tester) async {
      const grey = Color(0xFF767676);
      // The page paints it thinned over its surface.
      const dark = Color(0xFF000000);
      for (final ground in [null, dark]) {
        await _page(
          tester,
          resolved: listed(
            const LyricsList(
              activeWord: (
                color: null,
                mark: LyricsWordMark.underline,
                markColor: SkinRgbColor(0x767676),
              ),
            ),
          ),
          lyrics: timed,
          height: 220,
          playback: LyricPlayback(),
          ground: ground,
        );
        final mark = tester.widget<KTextSweep>(find.byType(KTextSweep)).mark!;
        expect(mark.fill, ground == null ? grey : isNot(grey));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('with animations off a glow still waits for the end of the '
        'line', (tester) async {
      final playback = LyricPlayback();
      await _page(
        tester,
        resolved: listed(
          const LyricsList(
            glow: 4,
            activeWord: (
              color: null,
              mark: LyricsWordMark.pill,
              markColor: null,
            ),
          ),
        ),
        lyrics: timed,
        height: 220,
        playback: playback,
        still: true,
      );
      List<Shadow>? shadows() => tester
          .widget<TranslatedLineText>(find.byType(TranslatedLineText))
          .shadows;
      playback.report(4100);
      await tester.pump(const Duration(milliseconds: 100));
      expect(shadows(), isNull);
      playback.report(7500);
      await tester.pump(const Duration(milliseconds: 100));
      expect(shadows(), hasLength(1));
    });

    testWidgets('what it hides leaves only the sung line', (tester) async {
      await _page(
        tester,
        resolved: listed(
          const LyricsList(
            past: LyricsOtherLines.hide,
            upcoming: LyricsOtherLines.hide,
          ),
        ),
        height: 220,
        line: 2,
      );
      expect(find.text('Line 2', findRichText: true), findsOneWidget);
      for (final other in ['Line 0', 'Line 1', 'Line 3', 'Line 4']) {
        expect(find.text(other, findRichText: true), findsNothing);
      }
    });
  });
}
