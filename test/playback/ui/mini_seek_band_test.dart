import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/seek_paint.dart';
import 'package:kanaru/src/playback/state/seek_bar_style_provider.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/playback/ui/mini_seek_band.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import '../support/ui_host.dart';

const _total = Duration(seconds: 200);

/// The card as the dock hosts it: with the dock's 8 dp around it (the card
/// has no margin of its own).
Widget _player(List<String> events) => Align(
  alignment: Alignment.bottomCenter,
  child: Padding(
    padding: const EdgeInsets.all(8),
    child: MiniPlayer(
      onOpen: () => events.add('open'),
      onOpenQueue: () => events.add('queue'),
    ),
  ),
);

/// The loaded track reports its duration, so the band can seek.
Future<void> _loaded(WidgetTester tester, UiHost host) async {
  await host.run(
    tester,
    () async => host.h.engine.emit(EngineLoaded(host.h.loadedToken, _total)),
  );
  await settleIo(tester);
}

Rect _band(WidgetTester tester) => tester.getRect(find.byType(MiniSeekBand));

/// The coloured line (the one clipped to the card corners).
Rect _line(WidgetTester tester) => tester.getRect(
  find.descendant(
    of: find.descendant(
      of: find.byType(MiniSeekBand),
      matching: find.byType(ClipRRect),
    ),
    matching: find.byType(Container),
  ),
);

/// The clip of the line: the whole card's shape, not the band's strip.
Finder _clip() => find.descendant(
  of: find.byKey(const ValueKey('seek-clip')),
  matching: find.byType(ClipRRect),
);

Finder _thumb() => find.descendant(
  of: find.byType(MiniSeekBand),
  matching: find.byType(AnimatedScale),
);

bool _thumbShown(WidgetTester tester) =>
    tester.widget<AnimatedScale>(_thumb()).scale == 1;

/// A change of state starts the animation on the next frame; run it out.
Future<void> _settleLook(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<TestGesture> _hover(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: _band(tester).center);
  await _settleLook(tester);
  return mouse;
}

/// A paint notifier that starts at [initial] instead of the stored value.
class _PaintStarts extends SettingNotifier<SeekPaint> {
  _PaintStarts(this.initial) : super(seekPaintSetting);

  final SeekPaint initial;

  @override
  SeekPaint build() => initial;
}

void main() {
  testWidgets('a custom seek bar colour does not reach the mini player', (
    tester,
  ) async {
    final host = await pumpWithPlayer(
      tester,
      _player([]),
      overrides: [
        seekPaintProvider.overrideWith(
          () => _PaintStarts(
            const SeekPaint(
              mode: SeekPaintMode.gradient,
              a: SeekBoxCustom(0xFFE53935),
              b: SeekBoxCustom(0xFF3949AB),
            ),
          ),
        ),
      ],
    );
    await _loaded(tester, host);
    // The mini player keeps its thin line of the theme colour: no styled
    // seek bar and no colours from the page.
    expect(find.byType(KWaveformSeekBar), findsNothing);
    expect(find.byType(KSquiggleSeekBar), findsNothing);
    expect(find.byType(KFlatStyledSeekBar), findsNothing);
    final scheme = Theme.of(tester.element(find.byType(MiniSeekBand)))
        .colorScheme;
    final line = tester.widget<Container>(
      find.descendant(
        of: find.descendant(
          of: find.byType(MiniSeekBand),
          matching: find.byType(ClipRRect),
        ),
        matching: find.byType(Container),
      ),
    );
    expect(line.color, scheme.primary.withValues(alpha: 0.24));
  });

  testWidgets('at rest the line is 2 dp on the card edge, no thumb', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _player([]));
    await _loaded(tester, host);
    final band = _band(tester);
    expect(band.height, MiniSeekBand.height);
    expect(_line(tester).height, 2);
    expect(_line(tester).bottom, band.bottom);
    expect(_thumbShown(tester), isFalse);
  });

  testWidgets(
    'the line is clipped to the whole card, radius 24, band stays 16',
    (tester) async {
      final host = await pumpWithPlayer(tester, _player([]));
      await _loaded(tester, host);
      final card = tester.getRect(find.byType(KFloatingBlock));
      final clip = tester.getRect(_clip());
      // The clip is the card's size and bottom aligned; the band keeps its hit
      // area of 16.
      expect(clip.height, MiniPlayer.height);
      expect(clip.bottom, card.bottom);
      expect(clip.width, card.width);
      expect(_band(tester).height, MiniSeekBand.height);
      final radius = tester.widget<ClipRRect>(_clip()).borderRadius;
      expect(radius, KRadius.floating);
      expect(KRadius.floating.bottomLeft, const Radius.circular(24));
        expect(_line(tester).bottom, card.bottom);
    },
  );

  testWidgets('hovering grows the line to 4 and shows a thumb on its centre', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _player([]));
    await _loaded(tester, host);
    await _hover(tester);
    final line = _line(tester);
    expect(line.height, 4);
    expect(line.bottom, _band(tester).bottom);
    expect(_thumbShown(tester), isTrue);
    final thumb = tester.getRect(_thumb());
    expect(thumb.size, const Size.square(12));
    expect(thumb.center.dy, line.center.dy);
    // Hangs below the card edge, within the 8 dp margin of the dock.
    expect(thumb.bottom - _band(tester).bottom, lessThanOrEqualTo(5));
  });

  testWidgets('dragging: line 6, thumb under the finger, time bubble up', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _player([]));
    await _loaded(tester, host);
    final band = _band(tester);
    final g = await tester.startGesture(Offset(band.left + 96, band.center.dy));
    await g.moveBy(const Offset(60, 0));
    await _settleLook(tester);
    expect(_line(tester).height, 6);
    expect(tester.getRect(_thumb()).center.dx, closeTo(band.left + 156, 0.5));
    expect(tester.getRect(_thumb()).center.dy, _line(tester).center.dy);
    // 156 / 384 of 3:20 = 1:21.
    final bubble = find.textContaining('1:21 / 3:20');
    expect(bubble, findsOneWidget);
    final card = tester.getRect(find.byType(MiniPlayer));
    expect(tester.getRect(bubble).bottom, lessThanOrEqualTo(card.top - 8));
    await host.run(tester, g.up);
    await _settleLook(tester);
    expect(find.textContaining('/ 3:20'), findsNothing);
    expect(_line(tester).height, 2);
  });

  testWidgets('the bubble keeps 8 dp from the card edges at both ends', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _player([]));
    await _loaded(tester, host);
    final band = _band(tester);
    final g = await tester.startGesture(Offset(band.left + 40, band.center.dy));
    await g.moveBy(const Offset(-40, 0));
    await g.moveBy(const Offset(-20, 0));
    await tester.pump();
    var bubble = tester.getRect(find.textContaining('0:00 / 3:20'));
    expect(bubble.left, greaterThanOrEqualTo(band.left + 8));
    await g.moveTo(Offset(band.right + 30, band.center.dy));
    await tester.pump();
    await tester.pump();
    bubble = tester.getRect(find.textContaining('3:20 / 3:20'));
    expect(bubble.right, lessThanOrEqualTo(band.right - 8));
    await host.run(tester, g.up);
  });

  testWidgets('the thumb centre stays inside the card at 0 and at the end', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _player([]));
    await _loaded(tester, host);
    await _hover(tester);
    final band = _band(tester);
    expect(tester.getRect(_thumb()).left, band.left, reason: 'progress 0');
    await host.run(tester, () async => host.h.engine.tickPosition(_total));
    await settleIo(tester);
    expect(tester.getRect(_thumb()).right, band.right, reason: 'progress 1');
  });

  testWidgets('a track that cannot seek has no fill and no thumb', (
    tester,
  ) async {
    await pumpWithPlayer(tester, _player([]));
    // No duration reported yet.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _band(tester).center);
    await _settleLook(tester);
    expect(_thumb(), findsNothing);
    expect(_line(tester).height, 2, reason: 'no growth on hover');
  });

  testWidgets('keyboard focus shows the thumb with a ring', (tester) async {
    final host = await pumpWithPlayer(tester, _player([]));
    await _loaded(tester, host);
    // Tab through the card and the buttons to the band.
    for (var i = 0; i < 8 && !_thumbShown(tester); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settleLook(tester);
    }
    expect(_thumbShown(tester), isTrue);
    expect(_line(tester).height, 4);
    final decoration =
        tester
                .widget<DecoratedBox>(
                  find.descendant(
                    of: _thumb(),
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .decoration
            as BoxDecoration;
    expect(decoration.boxShadow, isNotEmpty, reason: 'focus ring');
  });

  testWidgets('semantics: slider with value, ±5 s, disabled without duration', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final host = await pumpWithPlayer(tester, _player([]));
    SemanticsFinder slider() => find.semantics.byLabel('Playback position');
    expect(
      slider().evaluate().single,
      isSemantics(isSlider: true, hasEnabledState: true, isEnabled: false),
    );
    await _loaded(tester, host);
    expect(slider().evaluate().single.value, '0:00 of 3:20');
    await host.run(tester, () async => tester.semantics.increase(slider()));
    expect(
      (await tester.runAsync(() => host.h.c.position.first))!.position,
      const Duration(seconds: 5),
    );
    handle.dispose();
  });
}
