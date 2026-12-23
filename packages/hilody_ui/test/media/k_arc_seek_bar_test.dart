import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _total = Duration(seconds: 100);
final _g = ArcGeometry(width: 360);
final _out = _g.track(1);

/// What the bar and the things under it were told.
class _Log {
  final seeks = <Duration>[];
  final events = <String>[];
  final out = <double>[];
  final scrubs = <Duration?>[];
  final times = <Duration>[];
  final under = <String>[];
}

/// A custom thumb that is no sprite, as a round animated one.
class _RoundThumb implements KSkinThumb {
  @override
  Size get size => const Size(16, 16);
  @override
  Offset get anchor => const Offset(0.5, 0.5);
  @override
  bool get animated => false;
  @override
  KSkinColor? get tint => null;
  @override
  Map<String, KSkinColor> get recolor => const {};
  @override
  void paint(
    Canvas canvas,
    Rect dst, {
    required double time,
    required bool playing,
    required bool motion,
    Color? tint,
    Map<String, Color> recolorColours = const {},
  }) {}
}

Widget _page(
  _Log log, {
  Duration position = const Duration(seconds: 20),
  Duration? duration = _total,
  Object track = 'a',
  bool playing = false,
  bool enabled = true,
  bool reduceMotion = false,
  KSeekSkinStyle? skin,
}) => host(
  reduceMotion: reduceMotion,
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 360,
      height: 500,
      child: Stack(
        children: [
          // The cover under the bar, with the page's gestures.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => log.under.add('tap'),
              onHorizontalDragStart: (_) => log.under.add('sideways'),
              onVerticalDragStart: (_) => log.under.add('down'),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: KArcSeekBar(
              geometry: _g,
              position: position,
              duration: duration,
              track: track,
              enabled: enabled,
              playing: playing,
              skin: skin,
              onSeek: log.seeks.add,
              onSeekStart: () => log.events.add('start'),
              onSeekEnd: () => log.events.add('end'),
              onScrub: log.scrubs.add,
              onOut: log.out.add,
              timeLabel: (at) {
                log.times.add(at);
                return '${at.inSeconds}s';
              },
              cancelLabel: 'Release to cancel',
              semanticLabel: 'Seek',
              semanticValue: '0:20 of 1:40',
            ),
          ),
        ],
      ),
    ),
  ),
);

/// Lets the travel finish (250 out, 400 back).
Future<void> _travel(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

void main() {
  testWidgets('rests with nothing ticking and no times', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(log.out, isEmpty);
    expect(log.times, isEmpty);
    expect(tester.getSize(find.byType(KArcSeekBar)), Size(360, _g.barHeight));
  });

  for (final (what, change) in [
    ('a new song', (_Log log) => _page(log, track: 'b')),
    ('play', (_Log log) => _page(log, playing: true)),
  ]) {
    testWidgets('$what brings it out for three seconds', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_page(log));
      await tester.pumpWidget(change(log));
      await _travel(tester);
      expect(log.out.last, 1);
      expect(log.times, contains(_total));
      await tester.pump(const Duration(milliseconds: 2400));
      expect(log.out.last, 1);
      await tester.pump(const Duration(milliseconds: 200));
      await _travel(tester);
      expect(log.out.last, 0);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('reduced motion fades between the two places', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, reduceMotion: true));
    await tester.pumpWidget(_page(log, reduceMotion: true, playing: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Told the end at once, while the fade still runs.
    expect(log.out, [1]);
    final fade = tester.widget<Opacity>(
      find.descendant(
        of: find.byType(KArcSeekBar),
        matching: find.byType(Opacity),
      ),
    );
    expect(fade.opacity, inExclusiveRange(0, 1));
    await tester.pump(const Duration(seconds: 3));
    await _travel(tester);
    expect(log.out, [1, 0]);
  });

  testWidgets('a sprite thumb lies along the track, a round one stays up', (
    tester,
  ) async {
    final image = (await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    ))!;
    addTearDown(image.dispose);
    for (final (thumb, turned) in <(KSkinThumb, bool)>[
      (KSpriteThumb(image: image, size: const Size(16, 16)), true),
      (_RoundThumb(), false),
    ]) {
      final log = _Log();
      final skin = KSeekSkin(thumb: thumb);
      await tester.pumpWidget(const SizedBox());
      Widget page({bool playing = false}) => _page(
        log,
        playing: playing,
        position: const Duration(seconds: 90),
        skin: KSeekSkinStyle(
          skin: skin,
          colours: const KResolvedSkinColours(
            track: KSeekColors(a: Color(0xFFFF0000), b: Color(0xFFFF0000)),
          ),
        ),
      );
      await tester.pumpWidget(page());
      await tester.pumpWidget(page(playing: true));
      await _travel(tester);
      final layer = tester.widget<KSeekSkinLayer>(find.byType(KSeekSkinLayer));
      expect(layer.head, _out.point(0.9));
      expect(layer.turn, turned ? _out.slope(0.9) : 0);
      expect(layer.turn.abs(), turned ? greaterThan(math.pi / 36) : 0);
      await tester.pump(const Duration(seconds: 4));
    }
  });
}
