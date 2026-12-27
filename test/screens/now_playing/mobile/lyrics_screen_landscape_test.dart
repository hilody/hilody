import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/translation/track_translation_notifier.dart';
import 'package:hilody/src/lyrics/state/translation/translation_providers.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen_header.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_side_column.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show plainLyrics, syncedLyrics;
import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import '../support/lyrics_block.dart';

const _bar = 24.0;
const _wide = Size(873, 393);
const _small = Size(640, 360);
const _upright = Size(393, 873);

class _IdleTranslation extends TrackTranslation {
  _IdleTranslation(super.trackId);

  @override
  TranslationView build() => TranslationView.idle;
}

Future<void> _wait(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<UiHost> _open(
  WidgetTester tester, {
  Size size = _wide,
  double textScale = 1,
  TrackLyrics? lyrics,
  double left = 0,
  double right = 0,
  List<Override> overrides = const [],
}) async {
  final padding = FakeViewPadding(
    top: _bar,
    bottom: _bar,
    left: left,
    right: right,
  );
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  addTearDown(tester.view.reset);
  final shown = lyrics ?? LyricsShown(syncedLyrics(40));
  final host = await pumpPlayerPanel(
    tester,
    size: size,
    textScale: textScale,
    overrides: [
      playingLyricsProvider.overrideWithValue(
        PlayingLyrics(entryId: 1, trackId: const TrackId(1), lyrics: shown),
      ),
      playingLyricsLineProvider.overrideWithValue(5),
      trackLyricsProvider.overrideWith((ref, id) => shown),
      trackTranslationProvider.overrideWith2((id) => _IdleTranslation(id)),
      ...overrides,
    ],
  );
  await openNowPlaying(tester);
  // The sideways page has a button of its own; upright it is the deck.
  final button = find.byIcon(KIcons.lyrics).hitTestable();
  if (find.byType(NowPlayingSideColumn).evaluate().isEmpty) {
    await tapLyrics(tester);
  } else {
    await tester.tap(button);
  }
  await _wait(tester);
  await settleIo(tester);
  return host;
}

Finder _within(Type type) =>
    find.descendant(of: find.byType(LyricsScreen), matching: find.byType(type));

/// Lines of the lyrics wholly in their area.
int _fullLines(WidgetTester tester) {
  final area = tester.getRect(_within(LyricsBody));
  return _within(LyricsLine).evaluate().where((e) {
    final rect = tester.getRect(find.byWidget(e.widget));
    return rect.top >= area.top && rect.bottom <= area.bottom;
  }).length;
}

void main() {
  testWidgets('the progress line stands under a pixel and follows a seek', (
    tester,
  ) async {
    final reports = StreamController<PlaybackPosition>.broadcast();
    addTearDown(reports.close);
    await _open(
      tester,
      overrides: [
        playbackPositionProvider.overrideWith((ref) => reports.stream),
      ],
    );
    Future<double> report(int ms) async {
      reports.add(
        PlaybackPosition(
          entryId: 1,
          position: Duration(milliseconds: ms),
          duration: const Duration(minutes: 4),
        ),
      );
      await tester.pump();
      await tester.pump();
      return tester.widget<KProgressLine>(_within(KProgressLine)).value;
    }

    final at = await report(10000);
    expect(at, closeTo(10 / 240, 1e-9));
    expect(await report(10020), at);
    expect(await report(60000), closeTo(0.25, 1e-9));
  });

  for (final size in [_wide, _small]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('$size ×$scale: one-line header, buttons beside, no footer', (
        tester,
      ) async {
        await _open(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(_within(LyricsScreenHeader)).height, 48);
        expect(_within(NowPlayingSeekSlot), findsNothing);
        expect(_within(ShuffleButton), findsNothing);
        expect(_within(RepeatButton), findsNothing);
        expect(_within(KProgressLine), findsOneWidget);
        for (final button in [PreviousButton, PlayPauseButton, NextButton]) {
          final box = tester.getSize(_within(button));
          expect(box.width, greaterThanOrEqualTo(48), reason: '$button');
          expect(box.height, greaterThanOrEqualTo(48), reason: '$button');
        }
      });
    }
  }

  for (final (size, lines) in [(_wide, 3), (_small, 2)]) {
    testWidgets('$size ×2: at least $lines lines in full', (tester) async {
      await _open(tester, size: size, textScale: 2);
      expect(_fullLines(tester), greaterThanOrEqualTo(lines));
    });
  }

  testWidgets('a turn keeps the synced view, the sung line at its anchor', (
    tester,
  ) async {
    await _open(tester, size: _upright);
    final state = tester.state(_within(SyncedLyricsView));
    for (final size in [_wide, _upright]) {
      tester.view.physicalSize = size;
      await _wait(tester);
      expect(tester.takeException(), isNull);
      expect(tester.state(_within(SyncedLyricsView)), same(state));
      final area = tester.getRect(_within(SyncedLyricsView));
      final line = tester.getRect(
        find.ancestor(
          of: find.descendant(
            of: find.byType(LyricsScreen),
            matching: find.text('Line 5'),
          ),
          matching: find.byType(LyricsLine),
        ),
      );
      expect(
        line.top + .4 * line.height,
        closeTo(area.top + .4 * area.height, 2),
      );
    }
  });

  testWidgets('a turn keeps the share of plain lyrics scrolled', (
    tester,
  ) async {
    await _open(tester, size: _upright, lyrics: LyricsShown(plainLyrics(120)));
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: _within(LyricsBody),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    position().jumpTo(position().maxScrollExtent / 2);
    await tester.pump();
    tester.view.physicalSize = _wide;
    await _wait(tester);
    expect(position().pixels / position().maxScrollExtent, closeTo(0.5, 0.05));
  });

  testWidgets('a keyboard over the screen leaves it as it is', (tester) async {
    await _open(tester);
    final before = tester.getRect(_within(NextButton));
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    tester.view.padding = const FakeViewPadding(top: _bar);
    await _wait(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(_within(NextButton)), before);
  });

  testWidgets('the side margins hold the text and the buttons', (tester) async {
    await _open(tester, left: 32, right: 48);
    expect(tester.getRect(_within(LyricsBody)).left, greaterThanOrEqualTo(32));
    expect(
      tester.getRect(_within(NextButton)).right,
      lessThanOrEqualTo(873 - 48),
    );
  });

  testWidgets('a pull down on the header or the column closes', (tester) async {
    for (final column in [false, true]) {
      await _open(tester);
      final from = column
          ? tester.getRect(_within(PreviousButton)).topCenter -
                const Offset(0, 24)
          : tester.getRect(_within(LyricsScreenHeader)).center;
      await tester.dragFrom(from, const Offset(0, 300));
      await _wait(tester);
      expect(
        find.byType(LyricsScreen),
        findsNothing,
        reason: column ? 'column' : 'header',
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final lyrics in <TrackLyrics>[
    const LyricsNone(),
    const LyricsSearching(1),
  ]) {
    testWidgets('${lyrics.runtimeType} fits a small screen at ×2', (
      tester,
    ) async {
      await _open(tester, size: _small, textScale: 2, lyrics: lyrics);
      expect(tester.takeException(), isNull);
    });
  }

  for (final height in [260.0, 220.0]) {
    testWidgets('a window $height high keeps every button in reach', (
      tester,
    ) async {
      await _open(tester);
      tester.view.physicalSize = Size(393, height);
      await _wait(tester);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(_within(NextButton));
      await tester.pump();
      expect(_within(NextButton).hitTestable(), findsOneWidget);
    });
  }

  testWidgets('a computer keeps the footer', (tester) async {
    await _open(tester);
    expect(_within(NowPlayingSeekSlot), findsOneWidget);
    expect(_within(KProgressLine), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
