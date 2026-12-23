import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/state/lyrics_cover_side_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/media/domain/track_art.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover_sides.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart';

const _states = <TrackLyrics>[
  LyricsSearching(3),
  LyricsNotFound(asked: 1, off: 0),
  LyricsNotFound(asked: 0, off: 1),
  LyricsNone(reason: LyricsNoneReason.autoOff),
  LyricsNone(reason: LyricsNoneReason.notSearchable),
  LyricsLookupFailed(reason: LookupFailReason.network, asked: 1),
  LyricsLookupFailed(reason: LookupFailReason.needsConfig, asked: 1),
  LyricsNoSource(),
  LyricsOff(null),
];

/// The lyrics side alone, in a square of [side].
Future<LyricsUiHost> _pump(
  WidgetTester tester, {
  required TrackLyrics lyrics,
  required double side,
  double textScale = 1,
  Locale locale = const Locale('en'),
  LyricsDim? dim,
}) async {
  final host = LyricsUiHost(lyrics: lyrics, line: 1);
  if (dim != null) {
    await host.container.read(lyricsDimProvider.notifier).set(dim);
  }
  host.container.read(lyricsCoverSideProvider.notifier).turn();
  await host.pump(
    tester,
    Center(
      child: SizedBox.square(
        dimension: side,
        child: NowPlayingCoverSides(
          art: const ColoredBox(color: Colors.white),
          trackArt: TrackArt.ofOrNone(null),
          side: side,
          onOpenLyrics: () {},
        ),
      ),
    ),
    textScale: textScale,
    locale: locale,
  );
  await tester.pump(const Duration(milliseconds: 500));
  return host;
}

bool _inside(Rect inner, Rect outer) =>
    inner.left >= outer.left &&
    inner.top >= outer.top &&
    inner.right <= outer.right &&
    inner.bottom <= outer.bottom;

void main() {
  setUpAll(() async {
    // The test font is as wide as it is tall: load the real face.
    final loader = FontLoader('Nunito');
    for (final face in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final file = File('assets/fonts/Nunito-$face.ttf');
      if (!file.existsSync()) continue;
      loader.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
    await loader.load();
  });

  for (final side in [192.0, 223.0, 256.0, 329.0]) {
    for (final locale in ['en', 'vi']) {
      testWidgets('$locale, cover $side: every state keeps its button whole '
          'and in the box', (tester) async {
        for (final scale in [1.0, 1.3, 2.0]) {
          for (final lyrics in _states) {
            final reason = '$lyrics at $scale';
            await _pump(
              tester,
              lyrics: lyrics,
              side: side,
              textScale: scale,
              locale: Locale(locale),
            );
            expect(tester.takeException(), isNull, reason: reason);
            final box = tester.getRect(find.byType(NowPlayingCoverSides));
            final state = find.byType(KCompactState);
            expect(state, findsOneWidget, reason: reason);
            for (final part
                in find
                    .descendant(of: state, matching: find.byType(Text))
                    .evaluate()) {
              final render = part.renderObject! as RenderBox;
              final rect = render.localToGlobal(Offset.zero) & render.size;
              expect(_inside(rect, box), isTrue, reason: '$reason: $rect');
            }
            final button = find.byType(FilledButton);
            if (button.evaluate().isNotEmpty) {
              final rect = tester.getRect(button);
              expect(_inside(rect, box), isTrue, reason: '$reason: $rect');
              expect(rect.height, greaterThanOrEqualTo(48), reason: reason);
              final label = tester.renderObject<RenderParagraph>(
                find.descendant(of: button, matching: find.byType(Text)),
              );
              expect(label.didExceedMaxLines, isFalse, reason: reason);
            }
            await tester.pumpWidget(const SizedBox());
          }
        }
      });
    }
  }

  testWidgets('the long sentence goes first, then the icon', (tester) async {
    const lyrics = LyricsNotFound(asked: 3, off: 2);
    Future<(bool, bool)> shown(double side, double scale) async {
      await _pump(tester, lyrics: lyrics, side: side, textScale: scale);
      final state = find.byType(KCompactState);
      final got = (
        find
                .descendant(of: state, matching: find.byType(Text))
                .evaluate()
                .length ==
            3,
        find
            .descendant(of: state, matching: find.byIcon(KIcons.search))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpWidget(const SizedBox());
      return got;
    }

    expect(await shown(329, 1), (true, true));
    expect(await shown(223, 1.3), (false, true));
    expect(await shown(192, 2), (false, false));
  });

  for (final dim in LyricsDim.values) {
    testWidgets('$dim: a line not sung keeps 3 : 1 on a white cover', (
      tester,
    ) async {
      await _pump(
        tester,
        lyrics: LyricsShown(syncedLyrics(6)),
        side: 329,
        dim: dim,
      );
      final shade = tester
          .widgetList<ColoredBox>(
            find.descendant(
              of: find.byType(NowPlayingCoverSides),
              matching: find.byType(ColoredBox),
            ),
          )
          .map((box) => box.color)
          .firstWhere((color) => color.a > 0.5 && color.a < 1);
      final ground = Color.alphaBlend(shade, Colors.white);
      final painted = tester
          .renderObject<RenderParagraph>(find.text('Line 3'))
          .text
          .style!
          .color!;
      final text = Color.alphaBlend(painted, ground);
      expect(
        (text.computeLuminance() + 0.05) / (ground.computeLuminance() + 0.05),
        greaterThanOrEqualTo(3),
      );
    });
  }

  for (final (side, size) in [(223.0, 16.0), (329.0, 18.0)]) {
    testWidgets('cover $side: lines of $size', (tester) async {
      await _pump(tester, lyrics: LyricsShown(syncedLyrics(6)), side: side);
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('Line 3'))
            .text
            .style!
            .fontSize,
        size,
      );
    });
  }

  testWidgets('a song without a cover shows no sharp note behind the lyrics', (
    tester,
  ) async {
    await _pump(tester, lyrics: LyricsShown(syncedLyrics(6)), side: 329);
    expect(find.byType(KBlurredPicture), findsOneWidget);
    expect(find.byIcon(KIcons.songs), findsNothing);
  });
}
