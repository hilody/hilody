import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

Widget _row({
  bool? inline,
  String value = 'a',
  ValueChanged<String>? onChanged,
  String? description,
}) => Column(
  // The row keeps its own height, not the window's.
  children: [
    KSegmentedRow<String>(
      title: 'Hình',
      segments: const [
        KSegment(value: 'a', label: 'Đi'),
        KSegment(value: 'b', label: 'Theo nhạc'),
      ],
      value: value,
      onChanged: onChanged ?? (_) {},
      description: description,
      inline: inline,
    ),
  ],
);

double _segmentWidth(WidgetTester tester, String label) =>
    tester.getSize(find.bySemanticsLabel(label)).width;

void main() {
  final control = find.byType(KSegmented<String>);

  testWidgets('reports the choice, tonal and without a tick', (tester) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    final chosen = <String>[];
    await tester.pumpWidget(host(_row(onChanged: chosen.add)));
    expect(bySemanticsSelected('Đi'), findsOneWidget);
    await tester.tap(find.text('Theo nhạc'));
    expect(chosen, ['b']);
    expect(byCheckState(KCheckState.on), findsNothing);
    handle.dispose();
  });

  testWidgets('the stacked row is 48 high on mobile, 40 and at most 420 wide '
      'on desktop, its note under the control', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_row(description: 'Trôi đều.')));
    expect(tester.getSize(control).height, 48);
    expect(
      tester.getRect(find.text('Trôi đều.')).top,
      greaterThanOrEqualTo(tester.getRect(control).bottom),
    );
    expect(find.byType(KIconButton), findsNothing);
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(host(_row()));
    expect(tester.getSize(control).height, 40);
    expect(tester.getSize(control).width, lessThanOrEqualTo(420));
  });

  testWidgets('a compact row puts name and control on one line or the control '
      'under the name, as told', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_row(inline: true)));
    expect(
      tester.getCenter(find.text('Hình')).dy,
      tester.getCenter(control).dy,
    );
    expect(tester.getSize(control).width, greaterThanOrEqualTo(240));
    expect(tester.getSize(find.byType(KSegmentedRow<String>)).height, 52);
    await tester.pumpWidget(host(_row(inline: false)));
    expect(
      tester.getRect(control).top,
      greaterThanOrEqualTo(tester.getRect(find.text('Hình')).bottom),
    );
  });

  testWidgets('a compact control paints a 40 dp track in a 48 dp tap area', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final chosen = <String>[];
    await tester.pumpWidget(host(_row(inline: true, onChanged: chosen.add)));
    expect(tester.getSize(control).height, 48);
    final track = find.descendant(
      of: control,
      matching: find.byType(DecoratedBox),
    );
    expect(tester.getSize(track.first).height, 40);
    // Above the painted track, still the second segment.
    final rect = tester.getRect(control);
    await tester.tapAt(Offset(rect.right - 40, rect.top + 1));
    expect(chosen, ['b']);
  });

  testWidgets('compact segments are as wide as their labels need', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_row(inline: false)));
    // Label widths apart by 7 characters of 14, the spare split evenly.
    expect(
      _segmentWidth(tester, 'Theo nhạc') - _segmentWidth(tester, 'Đi'),
      closeTo(7 * 14, 2),
    );
    handle.dispose();
  });

  testWidgets('fitsInline grows with the text', (tester) async {
    late bool at322, at321, big;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) {
            at322 = KSegmentedRow.fitsInline(context, 322);
            at321 = KSegmentedRow.fitsInline(context, 321);
            big = KSegmentedRow.fitsInline(context, 400);
            return const SizedBox();
          },
        ),
        textScale: 1,
      ),
    );
    expect((at322, at321, big), (true, false, true));
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) {
            big = KSegmentedRow.fitsInline(context, 400);
            return const SizedBox();
          },
        ),
        textScale: 2,
      ),
    );
    expect(big, isFalse);
  });

  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('compact rows do not overflow at 320 ($name)', (tester) async {
      useWindow(tester, const Size(320, 800));
      await tester.pumpWidget(
        host(
          _row(inline: false, description: 'Trôi đều.'),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
