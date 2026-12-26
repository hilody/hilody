import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/lyrics_text_styles.dart';
import 'package:hilody/src/lyrics/ui/now_playing_sung_line.dart';
import 'package:hilody/src/lyrics/ui/style/chat_row.dart';
import 'package:hilody/src/lyrics/ui/style/code_row.dart' show codeFontFamily;
import 'package:hilody/src/lyrics/ui/style/lyrics_skin_paint.dart';
import 'package:hilody/src/lyrics/ui/style/route_row.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyric_playback.dart';
import '../lyrics_ui_host.dart';
import '../translation/translation_ui_host.dart';

const _id = 'skin-00000000000000000000000000000001';

class _Skins extends InstalledLyricsSkinsSourceNotifier {
  _Skins(this.spec);

  final LyricsSpec spec;

  @override
  AsyncValue<List<InstalledLyricsSkinRecord>> build() => AsyncData([
    InstalledLyricsSkinRecord(
      installId: _id,
      name: 'Skin',
      spec: spec,
      readPreview: null,
      previewLight: null,
      previewDark: null,
      hasUpdate: false,
    ),
  ]);
}

final _song = Lyrics(
  lines: const [
    LyricLine(Duration.zero, 'Line 0'),
    LyricLine(Duration(seconds: 4), 'Line 1'),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);

/// Two lines, a stretch without words, then the second voice.
final _duet = Lyrics(
  lines: [
    for (final (s, t) in [(0, 'A'), (4, 'B'), (8, ''), (9, 'C'), (12, 'D')])
      LyricLine(Duration(seconds: s), t),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);

class _Listing extends InstalledLyricsSkinsSourceNotifier {
  @override
  AsyncValue<List<InstalledLyricsSkinRecord>> build() => const AsyncLoading();
}

/// The lyrics screen of [_duet] at [line], drawn by [skins] as chosen.
Future<LyricsUiHost> _open(
  WidgetTester tester,
  InstalledLyricsSkinsSourceNotifier Function() skins, {
  required int line,
}) async {
  final playback = LyricPlayback();
  addTearDown(playback.dispose);
  final host = LyricsUiHost(
    lyrics: LyricsShown(_duet),
    line: line,
    extra: [
      ...playback.overrides,
      trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
      installedLyricsSkinsSourceProvider.overrideWith(skins),
    ],
  );
  await host.container
      .read(lyricsStyleChoiceProvider.notifier)
      .set(const SkinLyricsStyle(_id));
  await host.pump(tester, const LyricsBody(surface: KLyricsSurface.screen));
  await settleScroll(tester);
  return host;
}

Finder _rowOf(int i) =>
    find.byWidgetPredicate((w) => w is LyricsLine && w.index == i);

Color? _bubbleOf(WidgetTester tester, int i) {
  final bubble = tester.widget<AnimatedContainer>(
    find.descendant(of: _rowOf(i), matching: find.byKey(chatBubbleKey)),
  );
  return (bubble.decoration! as BoxDecoration).color;
}

void main() {
  testWidgets('a skin font the app ships in one weight is never emboldened, '
      'the others are', (tester) async {
    for (final (font, heavy) in [
      (LyricsSkinFont.vt323, false),
      (LyricsSkinFont.xanhMono, false),
      (LyricsSkinFont.itim, false),
      (LyricsSkinFont.plexMono, true),
      (LyricsSkinFont.sans, true),
    ]) {
      late List<FontWeight?> weights;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          home: lyricsSkinFace(
            LyricsSpec(kind: LyricsSkinKind.route, font: font),
            Builder(
              builder: (context) {
                weights = [
                  lyricsLineStyle(
                    context,
                    size: 20,
                    current: true,
                    dim: LyricsDim.light,
                  ).fontWeight,
                  SungLineRow.line.styleOf(context, Colors.black).fontWeight,
                  SungLineRow.deckNext
                      .styleOf(context, Colors.black)
                      .fontWeight,
                ];
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        weights,
        heavy
            ? [FontWeight.w700, FontWeight.w700, FontWeight.w600]
            : everyElement(FontWeight.w400),
        reason: '$font',
      );
    }
  });

  testWidgets('no lines are drawn while the chosen skin is being listed', (
    tester,
  ) async {
    await _open(tester, _Listing.new, line: 1);
    expect(find.byType(SyncedLyricsView), findsNothing);
  });

  testWidgets('a chat skin colours both voices, and keeps some of each '
      'colour once sung', (tester) async {
    final host = await _open(
      tester,
      () => _Skins(
        const LyricsSpec(
          kind: LyricsSkinKind.chat,
          primary: SkinRgbColor(0xffff00),
          secondary: SkinRgbColor(0x00ff00),
        ),
      ),
      line: 3,
    );
    final scheme = Theme.of(tester.element(find.byType(LyricsBody)))
        .colorScheme;
    Color sung(int rgb) => Color.alphaBlend(
      Color(0xff000000 | rgb).withValues(alpha: .24),
      scheme.surfaceContainerHighest,
    );
    expect(_bubbleOf(tester, 3), const Color(0xff00ff00));
    expect(_bubbleOf(tester, 1), sung(0xffff00));

    host.setLine(4);
    await settleScroll(tester);
    expect(_bubbleOf(tester, 3), sung(0x00ff00));
  });

  testWidgets('a route skin colours the stations', (tester) async {
    await _open(
      tester,
      () => _Skins(
        const LyricsSpec(
          kind: LyricsSkinKind.route,
          primary: SkinRgbColor(0x2b4c8c),
        ),
      ),
      line: 1,
    );
    final station = tester.widget<CustomPaint>(
      find.descendant(of: _rowOf(1), matching: find.byKey(routeStationKey)),
    );
    expect(
      (station.painter! as RouteStationPainter).scheme.primary,
      const Color(0xff2b4c8c),
    );
  });

  test('the ink reads on every skin colour, sung or not', () {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.teal);
    for (final colour in <SkinColor>[
      const SkinRgbColor(0xffff00),
      const SkinRgbColor(0x777777),
      for (final role in SkinRole.values) SkinRoleColor(role),
    ]) {
      final fill = lyricsSkinColour(colour, scheme)!;
      final ink = lyricsSkinInk(fill);
      final unsung = Color.alphaBlend(ink.withValues(alpha: .8), fill);
      expect(contrastRatio(ink, fill), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(unsung, fill), greaterThanOrEqualTo(3));
    }
  });

  testWidgets('a pale track colour is moved until it reads at 3 : 1', (
    tester,
  ) async {
    late ColorScheme track;
    late Color surface;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        home: lyricsSkinTrack(
          const LyricsSpec(
            kind: LyricsSkinKind.route,
            primary: SkinRgbColor(0xffff00),
          ),
          (context, scheme) {
            track = scheme;
            surface = Theme.of(context).colorScheme.surface;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(contrastRatio(track.primary, surface), greaterThanOrEqualTo(3));
    // Still mostly the skin's: not thrown away for the app's.
    expect(track.primary.r, greaterThan(track.primary.b));
  });

  for (final (kind, font, scale) in [
    (LyricsSkinKind.route, LyricsSkinFont.vt323, 1.28),
    (LyricsSkinKind.chat, LyricsSkinFont.alegreya, 1.1),
  ]) {
    testWidgets('${font.name} on the lyrics screen: words times $scale with '
        'their translation, rows as high, the app size for a script it lacks', (
      tester,
    ) async {
      for (final line in ['Line 1', '夜明け']) {
        final song = Lyrics(
          lines: [
            const LyricLine(Duration.zero, 'Line 0'),
            LyricLine(const Duration(seconds: 4), line),
          ],
          synced: true,
          origin: LyricsOrigin.tag,
        );
        Future<(double, double, double)> drawn(LyricsSkinFont face) async {
          final host = LyricsUiHost(
            lyrics: LyricsShown(song),
            line: 1,
            extra: [
              ...translationOverrides(),
              trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
              installedLyricsSkinsSourceProvider.overrideWith(
                () => _Skins(LyricsSpec(kind: kind, font: face)),
              ),
            ],
          );
          await host.container
              .read(lyricsStyleChoiceProvider.notifier)
              .set(const SkinLyricsStyle(_id));
          await host.pump(
            tester,
            const LyricsBody(surface: KLyricsSurface.screen),
            size: const Size(400, 800),
          );
          host.container.read(viewBox.notifier).set(readyView({line: 'Dịch'}));
          await turnTranslationOn(host.container);
          await settleScroll(tester);
          final row = find.byWidgetPredicate(
            (w) => w is LyricsLine && w.index == 1,
          );
          RenderParagraph of(String text) => tester.renderObject(
            find
                .descendant(
                  of: row,
                  matching: find.textContaining(text, findRichText: true),
                )
                .first,
          );
          final result = (
            of(line).text.style!.fontSize!,
            of('Dịch').text.style!.fontSize!,
            of(line).size.height,
          );
          await tester.pumpWidget(const SizedBox());
          return result;
        }

        final (size, added, high) = await drawn(LyricsSkinFont.sans);
        final (faced, facedAdded, facedHigh) = await drawn(font);
        final k = line == 'Line 1' ? scale : 1;
        expect(faced, moreOrLessEquals(size * k, epsilon: .01), reason: line);
        expect(
          facedAdded,
          moreOrLessEquals(added * k, epsilon: .01),
          reason: line,
        );
        expect(facedHigh, moreOrLessEquals(high, epsilon: 1), reason: line);
      }
    });
  }

  Future<LyricsUiHost> screen(
    WidgetTester tester,
    LyricsSpec spec,
    Lyrics song,
    String translated,
  ) async {
    final host = LyricsUiHost(
      lyrics: LyricsShown(song),
      line: song.synced ? 1 : -1,
      extra: [
        ...translationOverrides(),
        trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
        installedLyricsSkinsSourceProvider.overrideWith(() => _Skins(spec)),
      ],
    );
    await host.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(const SkinLyricsStyle(_id));
    await host.container.read(lyricsChatReplyProvider.notifier).set(true);
    await host.pump(
      tester,
      const LyricsBody(surface: KLyricsSurface.screen),
      size: const Size(400, 800),
    );
    host.container.read(viewBox.notifier).set(readyView({translated: 'Dịch'}));
    await turnTranslationOn(host.container);
    await settleScroll(tester);
    return host;
  }

  TextStyle styleOf(WidgetTester tester, String text) => tester
      .renderObject<RenderParagraph>(
        find.textContaining(text, findRichText: true).first,
      )
      .text
      .style!;

  // The faces of the two skins "Thư tay" and "Bảng giờ ga".
  for (final (font, scale) in [
    (LyricsSkinFont.alegreya, 1.1),
    (LyricsSkinFont.vt323, 1.28),
  ]) {
    testWidgets('${font.name}: the reply bubble is set $scale times as large, '
        'whatever its line is written in', (tester) async {
      for (final line in ['Line 1', '夜明け']) {
        final song = Lyrics(
          lines: [
            const LyricLine(Duration.zero, 'Line 0'),
            LyricLine(const Duration(seconds: 4), line),
          ],
          synced: true,
          origin: LyricsOrigin.tag,
        );
        Future<TextStyle> drawn(LyricsSkinFont face) async {
          await screen(
            tester,
            LyricsSpec(kind: LyricsSkinKind.chat, font: face),
            song,
            line,
          );
          final style = styleOf(tester, 'Dịch');
          await tester.pumpWidget(const SizedBox());
          return style;
        }

        final plain = await drawn(LyricsSkinFont.sans);
        final faced = await drawn(font);
        expect(
          faced.fontSize,
          moreOrLessEquals(plain.fontSize! * scale, epsilon: .01),
          reason: line,
        );
        expect(
          faced.fontSize! * faced.height!,
          moreOrLessEquals(plain.fontSize! * plain.height!, epsilon: .01),
          reason: line,
        );
        if (font == LyricsSkinFont.vt323) {
          expect(faced.fontWeight, FontWeight.w400, reason: line);
        }
      }
    });
  }

  testWidgets('lyrics without times under a chat or a train line skin are the '
      'plain ones of the app, in its own font and size', (tester) async {
    final song = Lyrics(
      lines: const [
        LyricLine(Duration.zero, 'Line 0'),
        LyricLine(Duration.zero, 'Line 1'),
      ],
      synced: false,
      origin: LyricsOrigin.tag,
    );
    for (final kind in [LyricsSkinKind.chat, LyricsSkinKind.route]) {
      Future<(String?, double?)> drawn(LyricsSkinFont face) async {
        await screen(
          tester,
          LyricsSpec(kind: kind, font: face),
          song,
          'Line 1',
        );
        final style = styleOf(tester, 'Line 1');
        await tester.pumpWidget(const SizedBox());
        return (style.fontFamily, style.fontSize);
      }

      expect(
        await drawn(LyricsSkinFont.vt323),
        await drawn(LyricsSkinFont.sans),
        reason: kind.name,
      );
    }
  });

  testWidgets('a chat skin colours the bubble and sets the words in its font '
      'at the same height', (tester) async {
    Future<(Color?, TextStyle, double)> open(LyricsSpec spec) async {
      final host = LyricsUiHost(
        lyrics: LyricsShown(_song),
        line: 1,
        extra: [
          trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
          installedLyricsSkinsSourceProvider.overrideWith(() => _Skins(spec)),
        ],
      );
      await host.container
          .read(lyricsStyleChoiceProvider.notifier)
          .set(const SkinLyricsStyle(_id));
      await host.pump(
        tester,
        const LyricsBody(surface: KLyricsSurface.screen),
        size: const Size(400, 800),
      );
      await settleScroll(tester);
      final row = find.byWidgetPredicate(
        (w) => w is LyricsLine && w.index == 1,
      );
      final bubble = tester.widget<AnimatedContainer>(
        find.descendant(of: row, matching: find.byKey(chatBubbleKey)),
      );
      final words = find.descendant(of: row, matching: find.text('Line 1'));
      final result = (
        (bubble.decoration! as BoxDecoration).color,
        DefaultTextStyle.of(tester.element(words)).style,
        tester.getSize(words).height,
      );
      await tester.pumpWidget(const SizedBox());
      return result;
    }

    final (_, plain, height) = await open(
      const LyricsSpec(kind: LyricsSkinKind.chat),
    );
    final (fill, faced, facedHeight) = await open(
      const LyricsSpec(
        kind: LyricsSkinKind.chat,
        font: LyricsSkinFont.mono,
        primary: SkinRgbColor(0xffff00),
      ),
    );
    expect(fill, const Color(0xffffff00));
    expect(faced.color, Colors.black);
    expect(faced.fontFamily, codeFontFamily);
    expect(faced.fontFamilyFallback, [plain.fontFamily]);
    expect(facedHeight, height);
  });
}
