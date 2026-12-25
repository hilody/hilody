import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_size.dart';
import 'package:hilody/src/lyrics/state/reading/open_lyrics.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/now_playing_deck_line.dart';
import 'package:hilody/src/lyrics/ui/now_playing_sung_line.dart';
import 'package:hilody/src/lyrics/ui/song_info/full_lyrics_lines.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyrics_ui_host.dart';

/// Only the lyrics screen (and the desktop tab, the same widget) and the
/// translate modal open the lyrics, so only they may start an AI reading.
void main() {
  const id = TrackId(1);
  final lyrics = syncedLyrics(3);

  Future<Set<TrackId>> openedBy(WidgetTester tester, Widget child) async {
    final host = LyricsUiHost(lyrics: LyricsShown(lyrics), line: 0);
    await host.pump(tester, child);
    await tester.pump();
    final open = host.container.read(openLyricsProvider);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    return open;
  }

  testWidgets('the lyrics screen opens the lyrics', (tester) async {
    expect(
      await openedBy(tester, const LyricsBody(surface: KLyricsSurface.screen)),
      {id},
    );
  });

  testWidgets('the lyrics on the cover open nothing', (tester) async {
    expect(
      await openedBy(tester, const LyricsBody(surface: KLyricsSurface.cover)),
      isEmpty,
    );
  });

  testWidgets('a hidden lyrics area opens nothing', (tester) async {
    expect(
      await openedBy(
        tester,
        const TickerMode(
          enabled: false,
          child: LyricsBody(surface: KLyricsSurface.tab),
        ),
      ),
      isEmpty,
    );
  });

  testWidgets('the sung line of Now Playing opens nothing', (tester) async {
    expect(
      await openedBy(
        tester,
        SungLine(
          trackId: id,
          lyrics: lyrics,
          translationSize: TranslationSize.medium,
        ),
      ),
      isEmpty,
    );
  });

  testWidgets('the lyrics page of the card opens nothing', (tester) async {
    expect(
      await openedBy(
        tester,
        DeckLyricLine(trackId: id, lyrics: lyrics, visible: true),
      ),
      isEmpty,
    );
  });

  testWidgets('the line under the title opens nothing', (tester) async {
    expect(
      await openedBy(
        tester,
        SungLine(
          trackId: id,
          lyrics: lyrics,
          translationSize: TranslationSize.medium,
          underTitle: true,
        ),
      ),
      isEmpty,
    );
  });

  testWidgets('the full lyrics of Song info open nothing', (tester) async {
    expect(
      await openedBy(
        tester,
        FullLyricsLines(
          trackId: id,
          lyrics: lyrics,
          stamps: false,
          selectable: false,
        ),
      ),
      isEmpty,
    );
  });

  testWidgets('a popped page closes the lyrics before it has left', (
    tester,
  ) async {
    final host = LyricsUiHost(lyrics: LyricsShown(lyrics), line: 0);
    await host.pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(
                body: LyricsBody(surface: KLyricsSurface.screen),
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(host.container.read(openLyricsProvider), {id});
    tester.state<NavigatorState>(find.byType(Navigator).last).pop();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(LyricsBody), findsOneWidget);
    expect(host.container.read(openLyricsProvider), isEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('closing the lyrics screen closes the lyrics', (tester) async {
    final host = LyricsUiHost(lyrics: LyricsShown(lyrics), line: 0);
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await host.pump(
      tester,
      ValueListenableBuilder(
        valueListenable: shown,
        builder: (_, on, _) => on
            ? const LyricsBody(surface: KLyricsSurface.screen)
            : const SizedBox(),
      ),
    );
    await tester.pump();
    expect(host.container.read(openLyricsProvider), {id});
    shown.value = false;
    await tester.pump();
    await tester.pump();
    expect(host.container.read(openLyricsProvider), isEmpty);
  });
}
