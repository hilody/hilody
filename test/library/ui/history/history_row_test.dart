import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../support/async_settle.dart';
import '../../../support/fake_playback_commands.dart';

import 'package:kanaru/src/plugins/state/remote_sources_provider.dart';

import '../../../support/blocked_source_support.dart';
import '../../history/state/fake_history_store.dart';
import 'history_page_harness.dart';

void main() {
  testWidgets('the third line is when the play began and which time it was', (
    tester,
  ) async {
    await pumpHistoryPage(
      tester,
      byYear: {
        2026: [
          playAt(1, DateTime(2026, 11, 20, 21, 42), ordinal: 6),
          playAt(2, DateTime(2026, 11, 20, 9, 5), ordinal: 1),
        ],
      },
    );
    expect(find.text('21:42 · lần thứ 6'), findsOneWidget);
    expect(find.text('09:05 · lần thứ 1'), findsOneWidget);
  });

  testWidgets('English words the same line', (tester) async {
    await pumpHistoryPage(
      tester,
      byYear: {
        2026: [playAt(1, DateTime(2026, 11, 20, 21, 42), ordinal: 6)],
      },
      locale: const Locale('en'),
    );
    expect(find.text('21:42 · play #6'), findsOneWidget);
  });

  testWidgets('a song of a removed plugin keeps the time, then says why', (
    tester,
  ) async {
    final h = await pumpHistoryPage(
      tester,
      byYear: {
        2026: [
          playAt(
            1,
            DateTime(2026, 11, 20, 21, 42),
            ordinal: 6,
            track: onlineSong(id: 1, title: 'Shape of You'),
          ),
        ],
      },
      overrides: [remoteSourcesProvider.overrideWithValue(removedSources())],
    );
    expect(find.text('21:42 · Plugin đã gỡ · Audius'), findsOneWidget);
    expect(find.text('21:42 · lần thứ 6'), findsNothing);
    await tester.tap(find.text('Shape of You'));
    await settleIo(tester, rounds: 1);
    expect(find.text('Plugin Audius đã gỡ.'), findsOneWidget);
    expect(h.playback.calls, isEmpty);
  });

  group('tap', () {
    testWidgets('plays the songs of that day from the tapped one, each once, '
        'without the ones that cannot play', (tester) async {
      final gone = info(2, title: 'Gone', status: TrackAvailability.missing);
      final again = info(1, title: 'One');
      final h = await pumpHistoryPage(
        tester,
        byYear: {
          2026: [
            playAt(1, DateTime(2026, 11, 20, 20), track: again, uid: 'a'),
            playAt(2, DateTime(2026, 11, 20, 19), track: gone, uid: 'b'),
            playAt(3, DateTime(2026, 11, 20, 18), uid: 'c'),
            playAt(4, DateTime(2026, 11, 20, 17), track: again, uid: 'd'),
            // Another day: not in the queue.
            playAt(5, DateTime(2026, 11, 19, 17), uid: 'e'),
          ],
        },
      );
      await tester.tap(find.text('Song 3'));
      await settleIo(tester, rounds: 1);
      final call = h.playback.calls.single as PlayTracksCall;
      expect(call.tracks.map((t) => t.value), [1, 3]);
      expect(call.startIndex, 1);
      expect(call.context.kind, PlayContextKind.history);
      expect(call.context.label, 'Lịch sử');
    });
  });

  group('Delete key', () {
    testWidgets('removes the focused play', (tester) async {
      final h = await pumpHistoryPage(
        tester,
        byYear: {
          2026: playsOverDays([2]),
        },
        width: 1400,
      );
      await focusRow(tester, 'Song 2');
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settleIo(tester, rounds: 1);
      expect(h.store.removed, [
        ['p2'],
      ]);
    });

    testWidgets('removes a play whose file is gone as well', (tester) async {
      final gone = info(7, title: 'Gone', status: TrackAvailability.missing);
      final h = await pumpHistoryPage(
        tester,
        byYear: {
          2026: [playAt(1, DateTime(2026, 11, 20, 9), track: gone)],
        },
        width: 1400,
      );
      await focusRow(tester, 'Gone');
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settleIo(tester, rounds: 1);
      expect(h.store.removed, [
        ['p1'],
      ]);
    });
  });

  testWidgets('selection by track: every row of a selected song shows it', (
    tester,
  ) async {
    final song = info(5, title: 'Five');
    final h = await pumpHistoryPage(
      tester,
      byYear: {
        2026: [
          playAt(1, DateTime(2026, 11, 20, 20), track: song, uid: 'a'),
          playAt(2, DateTime(2026, 11, 20, 19), track: song, uid: 'b'),
          playAt(3, DateTime(2026, 11, 20, 18), uid: 'c'),
        ],
      },
    );
    await tester.longPress(find.text('Five').first);
    await tester.pump();
    final cards = tester
        .widgetList<KMediaCard>(
          find.ancestor(
            of: find.text('Five'),
            matching: find.byType(KMediaCard),
          ),
        )
        .toList();
    expect(cards.map((c) => c.selected), [true, true]);
    h.store.hashCode;
  });
}
