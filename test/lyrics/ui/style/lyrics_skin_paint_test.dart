import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/style/chat_row.dart';
import 'package:hilody/src/lyrics/ui/style/code_row.dart' show codeFontFamily;
import 'package:hilody/src/lyrics/ui/style/lyrics_skin_paint.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyrics_ui_host.dart';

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

void main() {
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
