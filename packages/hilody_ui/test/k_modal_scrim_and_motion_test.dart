import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_modal_surface.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';
import 'support/scaled_host.dart';

Widget _openButton(void Function(BuildContext) onTap) => Builder(
  builder: (context) =>
      TextButton(onPressed: () => onTap(context), child: const Text('open')),
);

Color? _topBarrierColor(WidgetTester tester) =>
    tester.widget<ModalBarrier>(find.byType(ModalBarrier).last).color;

ColorScheme _scheme(WidgetTester tester) =>
    Theme.of(tester.element(find.text('open'))).colorScheme;

const _sortStrings = KSortDialogStrings(
  title: 'Sort',
  chosen: 'Active',
  notChosen: 'Available',
  reset: 'Reset',
  done: 'Done',
  dragHint: _idLabel,
  flipTooltip: _idLabel,
  flipSemantics: _pairLabel,
  remove: _idLabel,
  add: _idLabel,
);

String _idLabel(String s) => s;
String _pairLabel(String a, String b) => '$a $b';

void main() {
  group('modal scrim levels', () {
    testWidgets('showKDialog uses dim scrim (0.45)', (tester) async {
      useWindow(tester, const Size(1200, 800));
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => showKDialog<void>(
              c,
              builder: (_) => const AlertDialog(content: Text('dialog')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        _topBarrierColor(tester),
        _scheme(tester).scrim.withValues(alpha: KModalScrim.dim),
      );
    });

    testWidgets('kShowDialogCard uses dim scrim (0.45)', (tester) async {
      useWindow(tester, const Size(1200, 800));
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => kShowDialogCard<void>(
              c,
              maxWidth: KLayout.dialog,
              builder: (_) => const Text('card'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        _topBarrierColor(tester),
        _scheme(tester).scrim.withValues(alpha: KModalScrim.dim),
      );
    });

    testWidgets('kShowBottomSheet uses light scrim (0.32)', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => kShowBottomSheet<void>(
              c,
              maxHeightFraction: 0.5,
              builder: (_) => const SizedBox(height: 100, child: Text('sheet')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        _topBarrierColor(tester),
        _scheme(tester).scrim.withValues(alpha: KModalScrim.light),
      );
    });

    testWidgets('showKSideSheet uses light scrim (0.32)', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => showKSideSheet<void>(c, builder: (_) => const Text('side')),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        _topBarrierColor(tester),
        _scheme(tester).scrim.withValues(alpha: KModalScrim.light),
      );
    });

    testWidgets('showKAnchoredPanel uses none scrim (0)', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => showKAnchoredPanel<void>(
              c,
              anchor: const Rect.fromLTWH(40, 40, 100, 40),
              builder: (_) =>
                  const SizedBox(width: 200, height: 80, child: Text('panel')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final route = ModalRoute.of(tester.element(find.text('panel')));
      expect(
        route?.barrierColor,
        _scheme(tester).scrim.withValues(alpha: KModalScrim.none),
      );
      expect(_topBarrierColor(tester), isNull);
    });

    testWidgets('showKSortPopover uses none scrim (0)', (tester) async {
      useWindow(tester, const Size(1300, 800));
      final anchor = GlobalKey();
      await tester.pumpWidget(
        scaledHost(
          Builder(
            builder: (c) => TextButton(
              key: anchor,
              onPressed: () => showKSortPopover<String>(
                c,
                anchor: anchor,
                criteria: const [
                  KSortCriterion(value: 'title', label: 'Title'),
                ],
                selected: 'title',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final route = ModalRoute.of(tester.element(find.text('Title')));
      expect(
        route?.barrierColor,
        _scheme(tester).scrim.withValues(alpha: KModalScrim.none),
      );
      expect(_topBarrierColor(tester), isNull);
    });

    testWidgets('showKSortDialog uses dim scrim (0.45)', (tester) async {
      useWindow(tester, const Size(1200, 800));
      final chosen = ValueNotifier<List<KSortEntry<String>>>(const [
        KSortEntry(value: 'title', descending: false),
      ]);
      addTearDown(chosen.dispose);
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => showKSortDialog<String>(
              c,
              options: const [
                KSortOption(
                  value: 'title',
                  label: 'Title',
                  icon: KIcons.songs,
                  ascendingLabel: 'A-Z',
                  descendingLabel: 'Z-A',
                ),
              ],
              chosen: chosen,
              onAdd: (_) {},
              onRemove: (_) {},
              onFlip: (_) {},
              onMove: (_, _) {},
              onReset: () {},
              strings: _sortStrings,
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        _topBarrierColor(tester),
        _scheme(tester).scrim.withValues(alpha: KModalScrim.dim),
      );
    });

    testWidgets('the sort dialog scales in like every dialog', (tester) async {
      useWindow(tester, const Size(1200, 800));
      final chosen = ValueNotifier<List<KSortEntry<String>>>(const []);
      addTearDown(chosen.dispose);
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => showKSortDialog<String>(
              c,
              options: const [],
              chosen: chosen,
              onAdd: (_) {},
              onRemove: (_) {},
              onFlip: (_) {},
              onMove: (_, _) {},
              onReset: () {},
              strings: _sortStrings,
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final scales = tester.widgetList<ScaleTransition>(
        find.ancestor(
          of: find.byType(Dialog),
          matching: find.byType(ScaleTransition),
        ),
      );
      expect(scales.any((s) => s.scale.value < 1), isTrue);
    });

    testWidgets('showKLayeredMenu desktop uses dim scrim (0.45)', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => showKLayeredMenu(
              c,
              root: KMenuPage(
                title: 'Menu',
                groups: [
                  [KMenuRow(title: 'Play', onTap: () {})],
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        _topBarrierColor(tester),
        _scheme(tester).scrim.withValues(alpha: KModalScrim.dim),
      );
    });

    testWidgets('showKOverlayPage box uses dim scrim (0.45)', (tester) async {
      useWindow(tester, const Size(1300, 900));
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => showKOverlayPage<void>(
              c,
              title: 'Info',
              closeTooltip: 'Close',
              builder: (_) => const Text('overlay'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final expected = _scheme(tester).scrim.withValues(alpha: KModalScrim.dim);
      expect(
        find.byWidgetPredicate((w) => w is ColoredBox && w.color == expected),
        findsOneWidget,
      );
    });
  });

  group('dialog entrance motion', () {
    for (final (name, open) in [
      (
        'showKDialog',
        (BuildContext c) => showKDialog<void>(
          c,
          builder: (_) => const AlertDialog(content: Text('hello')),
        ),
      ),
      (
        'kShowDialogCard',
        (BuildContext c) => kShowDialogCard<void>(
          c,
          maxWidth: KLayout.dialog,
          builder: (_) => const SizedBox(
            width: KLayout.dialog,
            height: 120,
            child: Text('hello'),
          ),
        ),
      ),
    ]) {
      testWidgets('$name starts at scale 0.96 and reaches 1.0 after 160 ms', (
        tester,
      ) async {
        useWindow(tester, const Size(1200, 800));
        await tester.pumpWidget(scaledHost(_openButton(open)));
        await tester.tap(find.text('open'));
        await tester.pump();
        final scaleFinder = find.ancestor(
          of: find.text('hello'),
          matching: find.byType(ScaleTransition),
        );
        expect(scaleFinder, findsOneWidget);
        expect(
          tester.widget<ScaleTransition>(scaleFinder).scale.value,
          closeTo(0.96, 0.001),
        );
        await tester.pump(KMotion.dialogIn);
        expect(
          tester.widget<ScaleTransition>(scaleFinder).scale.value,
          closeTo(1.0, 0.001),
        );
      });

      testWidgets('$name with reduced motion skips scale and settles at 1.0', (
        tester,
      ) async {
        useWindow(tester, const Size(1200, 800));
        await tester.pumpWidget(
          scaledHost(_openButton(open), reduceMotion: true),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
        expect(
          find.ancestor(
            of: find.text('hello'),
            matching: find.byType(ScaleTransition),
          ),
          findsNothing,
        );
        final card = find
            .ancestor(of: find.text('hello'), matching: find.byType(Material))
            .first;
        expect(tester.getRect(card).width, closeTo(KLayout.dialog, 0.5));
      });
    }
  });
}
