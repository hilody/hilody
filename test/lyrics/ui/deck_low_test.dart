import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/resolved_lyrics_style_provider.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_state.dart';
import 'package:hilody/src/lyrics/ui/style/code_ground.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/deck_lyrics_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics_ui_host.dart';
import 'translation/translation_ui_host.dart';

const double _foot = 24;

const _paper = 0x1A0C2E;

/// A code skin with a ground of its own.
final _code = ResolvedLyricsStyle(
  LyricsStyle.code,
  skin: LyricsSpec(
    kind: LyricsSkinKind.code,
    code: LyricsCode(
      light: (
        background: [_paper],
        text: 0xFFFFFF,
        primary: null,
        secondary: null,
        function: null,
        code: null,
        comment: null,
        accent: null,
        line: null,
        pattern: null,
      ),
    ),
  ),
);

/// The lyrics page of the deck, [height] tall above the foot.
Future<LyricsUiHost> _page(
  WidgetTester tester, {
  required ResolvedLyricsStyle resolved,
  TrackLyrics? lyrics,
  double height = 144,
  int line = 1,
}) async {
  final shown = lyrics ?? LyricsShown(syncedLyrics(6));
  final host = LyricsUiHost(
    lyrics: shown,
    line: line,
    extra: <Override>[
      ...translationOverrides(target: 'vi'),
      playbackPositionProvider.overrideWith((ref) => const Stream.empty()),
      resolvedLyricsStyleProvider.overrideWithValue(resolved),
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
  await host.pump(
    tester,
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 360,
        height: height + _foot,
        child: Builder(
          builder: (context) => page.build(context, (
            size: Size(360, height + _foot),
            foot: _foot,
            line: height <= 46,
            moves: const AlwaysStoppedAnimation(0),
          )),
        ),
      ),
    ),
  );
  await tester.pump();
  expect(tester.takeException(), isNull);
  return host;
}

void main() {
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
}
