import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

/// A text column like the hero's: name, line 2, line 3 and a button.
Widget _column({
  String text = 'Artist',
  String? trailing,
  double width = 300,
  VoidCallback? onTap,
  VoidCallback? onPlay,
}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(
    width: width,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Name'),
        KDetailLine(text: text, onTap: onTap, trailing: trailing),
        const IgnorePointer(child: Text('3 songs')),
        const SizedBox(height: 8),
        GestureDetector(onTap: onPlay, child: const Text('Play')),
      ],
    ),
  ),
);

void main() {
  testWidgets('a tap on the link calls onTap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(_column(onTap: () => taps++)));
    await tester.tap(find.text('Artist'));
    expect(taps, 1);
  });

  testWidgets('the touch area reaches above and below the line', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(host(_column(onTap: () => taps++)));
    final r = tester.getRect(find.text('Artist'));
    await tester.tapAt(Offset(r.left + 5, r.top - 10));
    await tester.tapAt(Offset(r.left + 5, r.bottom + 10));
    expect(taps, 2);
  });

  testWidgets('the extra touch area adds no height', (tester) async {
    await tester.pumpWidget(host(_column(onTap: () {})));
    final link = tester.getSize(find.byType(KDetailLine)).height;
    await tester.pumpWidget(host(_column()));
    expect(tester.getSize(find.byType(KDetailLine)).height, link);
  });

  testWidgets('a tap on the button below does not open the link', (
    tester,
  ) async {
    var taps = 0;
    var plays = 0;
    await tester.pumpWidget(
      host(_column(onTap: () => taps++, onPlay: () => plays++)),
    );
    await tester.tap(find.text('Play'));
    expect(plays, 1);
    expect(taps, 0);
  });

  testWidgets('a tap on the trailing text does not open the link', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      host(_column(onTap: () => taps++, trailing: '2020')),
    );
    await tester.tap(find.text(' · 2020'));
    expect(taps, 0);
  });

  testWidgets('Tab reaches the link and Enter opens it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(_column(onTap: () => taps++)));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(taps, 1);
  });

  testWidgets('the link is a focusable link in semantics', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_column(onTap: () {})));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Artist')),
      isSemantics(
        label: 'Artist',
        isLink: true,
        isButton: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('without onTap it is plain text, not a link', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_column()));
    expect(
      tester.getSemantics(find.text('Artist')),
      isSemantics(label: 'Artist'),
    );
    handle.dispose();
  });

  testWidgets('a long name is cut before the year', (tester) async {
    await tester.pumpWidget(
      host(
        _column(
          text: 'A very long artist name that cannot fit in this width at all',
          trailing: '2020',
          width: 200,
          onTap: () {},
        ),
      ),
    );
    final link = tester.getRect(find.textContaining('A very long'));
    final year = tester.getRect(find.text(' · 2020'));
    expect(link.right, lessThanOrEqualTo(year.left + 0.5));
    expect(year.right, lessThanOrEqualTo(200.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a very long trailing text is cut, never overflows', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        _column(
          trailing: 'a trailing text that is far too long for the line',
          width: 200,
          onTap: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.byType(KDetailLine)).right,
      lessThanOrEqualTo(200.5),
    );
  });

  group('leading', () {
    const avatar = SizedBox.square(key: ValueKey('avatar'), dimension: 20);

    Widget withLeading({VoidCallback? onTap, double scale = 1}) => host(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: KDetailLine(text: 'Artist', onTap: onTap, leading: avatar),
        ),
      ),
      textScale: scale,
    );

    testWidgets('a tap on the avatar opens the link', (tester) async {
      var taps = 0;
      await tester.pumpWidget(withLeading(onTap: () => taps++));
      await tester.tap(find.byKey(const ValueKey('avatar')));
      expect(taps, 1);
    });

    testWidgets('the avatar sits before the text, centred on the line', (
      tester,
    ) async {
      await tester.pumpWidget(withLeading());
      final a = tester.getRect(find.byKey(const ValueKey('avatar')));
      final t = tester.getRect(find.text('Artist'));
      expect(a.right, lessThan(t.left));
      expect((a.center.dy - t.center.dy).abs(), lessThan(1));
    });

    testWidgets('screen readers still read only the text', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(withLeading(onTap: () {}));
      expect(
        tester.getSemantics(find.bySemanticsLabel('Artist')),
        isSemantics(
          label: 'Artist',
          isLink: true,
          isButton: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('no overflow at 200 % text', (tester) async {
      await tester.pumpWidget(withLeading(onTap: () {}, scale: 2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('right-to-left puts the avatar on the right', (tester) async {
      await tester.pumpWidget(
        host(
          Directionality(
            textDirection: TextDirection.rtl,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                child: KDetailLine(text: 'Artist', leading: avatar),
              ),
            ),
          ),
        ),
      );
      final a = tester.getRect(find.byKey(const ValueKey('avatar')));
      final t = tester.getRect(find.text('Artist'));
      expect(a.left, greaterThan(t.right - 1));
    });

    testWidgets('the avatar shows the click cursor and taps like the link', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(withLeading(onTap: () => taps++));
      await tester.tap(find.byKey(const ValueKey('avatar')));
      expect(taps, 1);
      final region = tester.widget<MouseRegion>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('avatar')),
              matching: find.byType(MouseRegion),
            )
            .first,
      );
      expect(region.cursor, SystemMouseCursors.click);
    });

    testWidgets('null leading keeps the line as it was', (tester) async {
      await tester.pumpWidget(host(_column(onTap: () {})));
      final plain = tester.getRect(find.byType(KDetailLine));
      final text = tester.getRect(find.text('Artist'));
      expect(find.byKey(const ValueKey('avatar')), findsNothing);
      // The text starts at the line's own left edge: nothing before it.
      expect(text.left, plain.left);
    });
  });
}
