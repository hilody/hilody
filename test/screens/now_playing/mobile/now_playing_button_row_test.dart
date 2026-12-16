import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader, LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_button_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../playback/ui/sleep_timer/sleep_timer_modal_host.dart';
import '../../../support/icon_button_finders.dart';

/// The row as the page lays it out: 24 dp from each screen edge.
Future<UiHost> _open(
  WidgetTester tester, {
  VoidCallback? onQueue,
  double width = 412,
  double textScale = 1,
}) => pumpWithPlayer(
  tester,
  Align(
    alignment: Alignment.topCenter,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: NowPlayingButtonRow(onQueue: onQueue),
    ),
  ),
  overrides: [
    sleepTimerProvider.overrideWith(FakeSleepTimer.new),
    ...sleepEstimates(),
  ],
  size: Size(width, 915),
  textScale: textScale,
);

/// The same row with Vietnamese captions, the longest ones.
Future<UiHost> _openVi(
  WidgetTester tester, {
  double width = 412,
  double textScale = 1,
  int? queueTracks,
}) => pumpWithPlayer(
  tester,
  Builder(
    builder: (context) => Localizations.override(
      context: context,
      locale: const Locale('vi'),
      child: const Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: NowPlayingButtonRow(onQueue: null),
        ),
      ),
    ),
  ),
  overrides: [
    sleepTimerProvider.overrideWith(FakeSleepTimer.new),
    ...sleepEstimates(queueTracks: queueTracks ?? 7),
  ],
  size: Size(width, 915),
  textScale: textScale,
);

FakeSleepTimer _timer(UiHost host) =>
    host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer;

Finder get _tiles => find.byType(KActionTile);
Finder get _sleepTile => byActionTile(RegExp(r'^Sleep timer'));
Finder get _askAiTile => byActionTile('Ask AI · Coming soon');
Finder get _playlistTile => byActionTile('Add to playlist');

void main() {
  testWidgets('Sleep timer, Ask AI, Playlist, Queue: in this order, equal, 56 '
      'high, 8 apart; the captions add nothing to the names', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, onQueue: () {});
    expect(_tiles, findsNWidgets(4));
    final rects = [for (var i = 0; i < 4; i++) tester.getRect(_tiles.at(i))];
    for (final r in rects) {
      expect(r.height, 56);
      expect(r.width, closeTo(rects.first.width, 0.01));
    }
    for (var i = 1; i < 4; i++) {
      expect(rects[i].left - rects[i - 1].right, 8);
    }
    const labels = [
      'Sleep timer',
      'Ask AI · Coming soon',
      'Add to playlist',
      'Queue, song 1 of 6',
    ];
    expect([
      for (var i = 0; i < 4; i++) tester.getSemantics(_tiles.at(i)).label,
    ], labels);
    expect(
      tester.semantics.simulatedAccessibilityTraversal().map((n) => n.label),
      containsAllInOrder(labels),
    );
    expect(
      [for (final t in tester.widgetList<KActionTile>(_tiles)) t.caption],
      ['Sleep', 'Ask AI', 'Playlist', '1/6'],
    );
    handle.dispose();
  });

  testWidgets('Tab visits enabled tiles from left to right', (tester) async {
    await _open(tester, onQueue: () {});
    for (final tile in [_sleepTile, _playlistTile, byQueueTile()]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(focusedWithin(tester, tile), isTrue, reason: '$tile');
    }
  });

  testWidgets('the whole queue tile is the button, corners and edges '
      'included', (tester) async {
    var queue = 0;
    await _open(tester, onQueue: () => queue++);
    final t = tester.getRect(byQueueTile());
    for (final p in [
      t.topLeft + const Offset(2, 2),
      t.topRight + const Offset(-2, 2),
      t.bottomLeft + const Offset(2, -2),
      t.bottomRight + const Offset(-2, -2),
      t.centerLeft + const Offset(2, 0),
      t.topCenter + const Offset(0, 2),
    ]) {
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(KMotion.press);
    }
    expect(queue, 6);
  });

  testWidgets('Ask AI is one disabled button node covering the tile', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester, onQueue: () {});
    final node = tester.getSemantics(_askAiTile);
    expect(
      node,
      isSemantics(
        label: 'Ask AI · Coming soon',
        isButton: true,
        isEnabled: false,
      ),
    );
    expect(node.rect.size, tester.getSize(_askAiTile));
    handle.dispose();
  });

  testWidgets('Playlist is an enabled button with the picker tooltip while '
      'a song plays', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, onQueue: () {});
    expect(tester.widget<KActionTile>(_playlistTile).onPressed, isNotNull);
    final node = tester.getSemantics(_playlistTile);
    expect(
      node,
      isSemantics(label: 'Add to playlist', isButton: true, isEnabled: true),
    );
    expect(node.rect.size, tester.getSize(_playlistTile));
    handle.dispose();
  });

  final timers = <(String, SleepTimerState)>[
    ('minutes', runningMinutes()),
    (
      '1 h 30',
      runningMinutes(remaining: const Duration(hours: 1, minutes: 29)),
    ),
    ('720 minutes', runningMinutes(remaining: const Duration(hours: 12))),
    ('held', runningMinutes(held: true)),
    ('tracks', runningTracks()),
    ('end of album', runningEndOf(SleepTimerMode.endOfAlbum)),
    ('end of queue', runningEndOf(SleepTimerMode.endOfQueue)),
  ];

  /// The caption texts drawn inside the four tiles.
  List<String> captionsShown(WidgetTester tester) => [
    for (var i = 0; i < 4; i++)
      for (final t in tester.widgetList<Text>(
        find.descendant(of: _tiles.at(i), matching: find.byType(Text)),
      ))
        t.data!,
  ];

  List<Offset> iconCentres(WidgetTester tester) => [
    for (var i = 0; i < 4; i++)
      tester.getCenter(
        find.descendant(of: _tiles.at(i), matching: find.byType(Icon)).first,
      ),
  ];

  group('with the bundled Nunito', () {
    setUpAll(() async {
      // The test font is as wide as it is tall: load the real face.
      final loader = FontLoader('Nunito');
      for (final f in ['Regular', 'Medium', 'Bold']) {
        final bytes = File('assets/fonts/Nunito-$f.ttf').readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await loader.load();
    });

    for (final (width, scale, shown) in [
      (412.0, 1.3, true),
      (412.0, 1.5, true),
      (360.0, 1.5, true),
      (320.0, 1.5, false),
      (412.0, 2.0, false),
    ]) {
      testWidgets('at $width dp and ${scale * 100} % text the Vietnamese '
          'captions ${shown ? 'show' : 'are all gone'}', (tester) async {
        final host = await _openVi(tester, width: width, textScale: scale);
        _timer(host).set(runningMinutes());
        await tester.pump();
        expect(captionsShown(tester), hasLength(shown ? 4 : 0));
      });
    }

    // 150 % text, English. At 360 dp (tile 72) even "0:00:00" (60.7 + 4) fits;
    // at 328 dp (tile 64) it does not, and "Ask AI" (49.5 + 4) still does.
    for (final (width, hidesPastAnHour) in [(360.0, false), (328.0, true)]) {
      testWidgets('$width dp, 150 % text, English: a timer extended past an '
          'hour ${hidesPastAnHour ? 'hides all four captions for the run' : 'keeps all four'}'
          ', another mode follows its own widest value', (tester) async {
        final host = await _open(tester, width: width, textScale: 1.5);
        List<String> shown() => captionsShown(tester);
        expect(shown(), hasLength(4));
        // Under an hour the widest value is "00:00": it fits.
        _timer(host).set(runningMinutes());
        await tester.pump();
        expect(shown(), ['23:41', 'Ask AI', 'Playlist', '1/6']);
        // +1 hour: the widest value becomes "0:00:00" for the whole run: the
        // same decision on every tick.
        for (final left in [
          const Duration(hours: 1, minutes: 23, seconds: 41),
          const Duration(hours: 1, minutes: 23, seconds: 40),
          const Duration(hours: 1, minutes: 10),
          const Duration(hours: 1, seconds: 1),
        ]) {
          _timer(host).set(runningMinutes(remaining: left));
          await tester.pump();
          expect(shown(), hasLength(hidesPastAnHour ? 0 : 4), reason: '$left');
          expect(tester.takeException(), isNull);
        }
        // Another mode is a new run: its widest caption is "Album".
        _timer(host).set(runningEndOf(SleepTimerMode.endOfAlbum));
        await tester.pump();
        expect(shown(), ['Album', 'Ask AI', 'Playlist', '1/6']);
        _timer(host).set(const SleepTimerState.off());
        await tester.pump();
        expect(shown(), ['Sleep', 'Ask AI', 'Playlist', '1/6']);
      });
    }

    for (final width in [412.0, 360.0]) {
      testWidgets('at $width dp a four-digit queue ("1234 bài") and the '
          '"Cuối hàng" it falls back to keep all four captions', (
        tester,
      ) async {
        final host = await _openVi(tester, width: width, queueTracks: 1234);
        _timer(host).set(runningEndOf(SleepTimerMode.endOfQueue));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(captionsShown(tester), [
          '1234 bài',
          'Hỏi AI',
          'Playlist',
          '1/6',
        ]);
      });
    }

    for (final width in [412.0, 360.0]) {
      testWidgets('at $width dp and 100 %: every caption of every sleep '
          'state shows and nothing moves between states', (tester) async {
        final host = await _open(tester, width: width);
        final tiles = [
          for (var i = 0; i < 4; i++) tester.getRect(_tiles.at(i)),
        ];
        final icons = iconCentres(tester);
        expect(captionsShown(tester), ['Sleep', 'Ask AI', 'Playlist', '1/6']);
        for (final (state, caption) in [
          (runningMinutes(), '23:41'),
          (runningMinutes(held: true), '23:41'),
          (
            runningMinutes(
              remaining: const Duration(hours: 1, minutes: 29, seconds: 41),
            ),
            '1:29:41',
          ),
          (runningMinutes(remaining: const Duration(hours: 12)), '12:00:00'),
          (runningTracks(), '3 tracks'),
          (runningEndOf(SleepTimerMode.endOfAlbum), 'Album'),
          (runningEndOf(SleepTimerMode.endOfQueue), '7 tracks'),
        ]) {
          _timer(host).set(state);
          await tester.pump();
          expect(tester.takeException(), isNull, reason: caption);
          expect(captionsShown(tester), [
            caption,
            'Ask AI',
            'Playlist',
            '1/6',
          ], reason: caption);
          expect([
            for (var i = 0; i < 4; i++) tester.getRect(_tiles.at(i)),
          ], tiles);
          expect(iconCentres(tester), icons, reason: caption);
        }
      });

      testWidgets('at $width dp the Vietnamese captions, "1:29:41", '
          '"12:00:00" and "7 bài" fit', (tester) async {
        final host = await _openVi(tester, width: width);
        expect(captionsShown(tester), ['Hẹn giờ', 'Hỏi AI', 'Playlist', '1/6']);
        for (final (state, caption) in [
          (
            runningMinutes(
              remaining: const Duration(hours: 1, minutes: 29, seconds: 41),
            ),
            '1:29:41',
          ),
          (runningMinutes(remaining: const Duration(hours: 12)), '12:00:00'),
          (runningEndOf(SleepTimerMode.endOfQueue), '7 bài'),
        ]) {
          _timer(host).set(state);
          await tester.pump();
          expect(captionsShown(tester), [caption, 'Hỏi AI', 'Playlist', '1/6']);
        }
      });
    }
  });

  for (final (width, scale) in [
    (412.0, 1.0),
    (412.0, 1.3),
    (412.0, 1.5),
    (412.0, 2.0),
    (360.0, 1.0),
    (360.0, 1.3),
    (360.0, 1.5),
    (360.0, 2.0),
  ]) {
    testWidgets('sleep tile at $width dp, ${scale * 100} % text: no overflow, '
        'tiles stay put, captions on all four or none', (tester) async {
      final host = await _open(tester, width: width, textScale: scale);
      final tiles = [for (var i = 0; i < 4; i++) tester.getRect(_tiles.at(i))];
      for (final (name, state) in timers) {
        _timer(host).set(state);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: name);
        expect(
          [for (var i = 0; i < 4; i++) tester.getRect(_tiles.at(i))],
          tiles,
          reason: name,
        );
        final shown = captionsShown(tester);
        expect(shown.length, anyOf(0, 4), reason: name);
        if (scale >= 2) expect(shown, isEmpty, reason: name);
        // Icon only: the icon is centred in its tile.
        if (shown.isEmpty) {
          for (var i = 0; i < 4; i++) {
            expect(iconCentres(tester)[i], tiles[i].center, reason: name);
          }
        }
      }
      _timer(host).set(const SleepTimerState.off());
      await tester.pump();
      expect([for (var i = 0; i < 4; i++) tester.getRect(_tiles.at(i))], tiles);
    });
  }

  testWidgets('the row measures the widest value of the run, and a tick '
      'leaves the row alone', (tester) async {
    final host = await _open(tester, width: 700);
    KActionTileRow row() =>
        tester.widget<KActionTileRow>(find.byType(KActionTileRow));
    expect(row().captions, ['Sleep', 'Ask AI', 'Playlist', '6/6']);
    for (final (state, widest) in [
      (runningMinutes(), '00:00'),
      (
        runningMinutes(remaining: const Duration(hours: 1, minutes: 29)),
        '0:00:00',
      ),
      (runningMinutes(remaining: const Duration(hours: 12)), '00:00:00'),
      (runningTracks(), '5 tracks'),
    ]) {
      _timer(host).set(state);
      await tester.pump();
      expect(row().captions, ['Sleep', widest, 'Ask AI', 'Playlist', '6/6']);
    }
    // Counting down inside one run: the same row, not rebuilt.
    _timer(host)
        .set(runningMinutes(remaining: const Duration(hours: 1, minutes: 29)));
    await tester.pump();
    final before = row();
    for (final left in [
      const Duration(hours: 1, minutes: 28),
      const Duration(hours: 1, minutes: 10),
      const Duration(hours: 1, seconds: 1),
    ]) {
      _timer(host).set(runningMinutes(remaining: left));
      await tester.pump();
      expect(identical(row(), before), isTrue, reason: '$left');
    }
  });

  testWidgets('the sleep caption is primary while running and '
      'onSurfaceVariant at 70 % while held; the tile does not fade', (
    tester,
  ) async {
    final host = await _open(tester, width: 700);
    final scheme = Theme.of(tester.element(_sleepTile)).colorScheme;
    Color? color() => tester
        .widget<Text>(
          find.descendant(of: _sleepTile, matching: find.byType(Text)),
        )
        .style
        ?.color;
    Color fill() =>
        (tester
                .widgetList<DecoratedBox>(
                  find.descendant(
                    of: _sleepTile,
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .map((b) => b.decoration)
                .whereType<ShapeDecoration>()
                .single)
            .color!;
    expect(color(), scheme.onSurfaceVariant);
    final idle = fill();
    _timer(host).set(runningMinutes());
    await tester.pump();
    expect(color(), scheme.primary);
    expect(fill(), idle);
    _timer(host).set(runningMinutes(held: true));
    await tester.pump();
    expect(color(), scheme.onSurfaceVariant.withValues(alpha: 0.7));
    expect(tester.widget<KDotIcon>(find.byType(KDotIcon)).held, isTrue);
    expect(fill(), idle);
  });

  testWidgets('a disabled tile dims its icon and caption to 38 %', (
    tester,
  ) async {
    await _open(tester, width: 700);
    final scheme = Theme.of(tester.element(_askAiTile)).colorScheme;
    final dimmed = scheme.onSurface.withValues(alpha: 0.38);
    expect(
      tester
          .widget<Icon>(
            find.descendant(of: _askAiTile, matching: find.byType(Icon)),
          )
          .color,
      dimmed,
    );
    expect(
      tester
          .widget<Text>(
            find.descendant(of: _askAiTile, matching: find.byType(Text)),
          )
          .style
          ?.color,
      dimmed,
    );
  });

  testWidgets('the caption is the value, shown on a roomy tile, gone at 200 % '
      'text; the state stays in the name', (tester) async {
    final host = await _open(tester, width: 700);
    _timer(host).set(runningMinutes());
    await tester.pump();
    expect(
      find.descendant(of: _sleepTile, matching: find.text('23:41')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    final big = await _open(tester, width: 700, textScale: 2);
    _timer(big).set(runningMinutes());
    await tester.pump();
    expect(
      find.descendant(of: _sleepTile, matching: find.text('23:41')),
      findsNothing,
    );
    expect(find.byType(KDotIcon), findsOneWidget);
    expect(tester.widget<KActionTile>(_sleepTile).tooltip, contains('23:41'));
  });

  testWidgets('a tap on the sleep tile opens the timer; focus returns to it '
      'after Tắt', (tester) async {
    final host = await _open(tester);
    _timer(host).set(runningMinutes());
    await tester.pump();
    await tester.tap(_sleepTile);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Turn off timer'));
    expect(_timer(host).state.active, isFalse);
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<KActionTile>(_sleepTile).focusNode!.hasPrimaryFocus,
      isTrue,
    );
  });
}
