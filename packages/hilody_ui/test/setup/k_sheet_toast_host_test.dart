import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _longMessage =
    'Đã đặt Neon về gốc plugin. Màu, mật độ và mọi thông số khác của kiểu này '
    'đều quay về giá trị mà plugin khai báo ban đầu.';

/// A host with one button that shows a toast (and one that shows a second).
Widget _app({
  String message = 'Đã đặt Neon về gốc plugin.',
  required void Function() onUndo,
}) => KSheetToastHost(
  child: Builder(
    builder: (context) => SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: () => KSheetToastHost.show(
              context,
              message,
              actionLabel: 'Hoàn tác',
              onAction: onUndo,
            ),
            child: const Text('toast'),
          ),
          TextButton(
            onPressed: () =>
                KSheetToastHost.show(context, 'Một thông báo khác.'),
            child: const Text('second'),
          ),
          const SizedBox(height: 200, child: Text('content')),
        ],
      ),
    ),
  ),
);

/// The strip is the one scaffold inside the host (the page's own is above).
Finder get _strip => find.descendant(
  of: find.byType(KSheetToastHost),
  matching: find.byType(Scaffold),
);

void main() {
  testWidgets('a toast requested during rebuild appears after layout', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    Widget page(bool notify) => host(
      KSheetToastHost(
        child: Builder(
          builder: (context) {
            if (notify) KSheetToastHost.show(context, 'Ready');
            return const SizedBox.expand();
          },
        ),
      ),
    );
    await tester.pumpWidget(page(false));
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    expect(find.text('Ready').hitTestable(), findsOneWidget);
  });

  testWidgets('dialog toast ignores the desktop shell insets', (tester) async {
    useWindow(tester, const Size(1200, 800));
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Theme(
            data: Theme.of(context).copyWith(
              snackBarTheme: const SnackBarThemeData(
                insetPadding: EdgeInsets.symmetric(horizontal: 320),
              ),
            ),
            child: Center(
              child: SizedBox(
                width: 440,
                height: 300,
                child: KSheetToastHost(
                  overBottom: true,
                  child: Builder(
                    builder: (inner) => TextButton(
                      onPressed: () => KSheetToastHost.show(inner, 'Ready'),
                      child: const Text('show'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
    final message = find.text('Ready');
    expect(message.hitTestable(), findsOneWidget);
    final bounds = tester.getRect(find.byType(KSheetToastHost));
    expect(bounds.intersect(tester.getRect(message)), tester.getRect(message));
  });

  testWidgets('mobile: the strip exists only while a toast is up', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    var undone = 0;
    await tester.pumpWidget(host(_app(onUndo: () => undone++)));
    expect(_strip, findsNothing);
    await tester.tap(find.text('toast'));
    await tester.pumpAndSettle();
    expect(_strip, findsOneWidget);
    expect(find.text('Đã đặt Neon về gốc plugin.'), findsOneWidget);
    expect(find.text('Hoàn tác').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Hoàn tác'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(_strip, findsNothing, reason: 'closed by the action');
  });

  testWidgets('mobile: content under the strip takes touches when no toast', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_app(onUndo: () {})));
    expect(find.text('content').hitTestable(), findsOneWidget);
  });

  testWidgets('mobile: a replaced toast keeps the strip', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_app(onUndo: () {})));
    await tester.tap(find.text('toast'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('second'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Một thông báo khác.'), findsOneWidget);
    expect(_strip, findsOneWidget);
  });

  testWidgets('outside a host show falls back to the root messenger', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => KSheetToastHost.show(context, 'Gốc'),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Gốc'), findsOneWidget);
  });

  testWidgets('desktop: a toast shows with no strip toggling', (tester) async {
    useWindow(tester, const Size(1400, 900));
    var undone = 0;
    await tester.pumpWidget(host(_app(onUndo: () => undone++)));
    final before = _strip.evaluate().length;
    await tester.tap(find.text('toast'));
    await tester.pumpAndSettle();
    expect(_strip.evaluate().length, before);
    expect(find.text('Hoàn tác').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Hoàn tác'));
    expect(undone, 1);
  });

  testWidgets(
    '200 % text, long message: the whole toast fits and is tappable',
    (tester) async {
      useWindow(tester, const Size(400, 800));
      var undone = 0;
      await tester.pumpWidget(
        host(_app(message: _longMessage, onUndo: () => undone++), textScale: 2),
      );
      await tester.tap(find.text('toast'));
      await tester.pumpAndSettle();
      final strip = tester.getRect(_strip);
      final bar = tester.getRect(find.byType(SnackBar));
      expect(bar.top, greaterThanOrEqualTo(strip.top));
      expect(bar.bottom, lessThanOrEqualTo(strip.bottom));
      expect(tester.takeException(), isNull);
      expect(find.text('Hoàn tác').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Hoàn tác'));
      expect(undone, 1);
    },
  );

  testWidgets('disposing the host with a toast up does not throw', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_app(onUndo: () {})));
    await tester.tap(find.text('toast'));
    await tester.pump();
    await tester.pumpWidget(host(const SizedBox()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('measuring the toast leaves no TextPainter behind', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_app(onUndo: () {})));
    final alive = <Object>{};
    var made = 0;
    void listener(ObjectEvent event) {
      if (event.object is! TextPainter) return;
      if (event is ObjectCreated) {
        made++;
        alive.add(event.object);
      } else if (event is ObjectDisposed) {
        alive.remove(event.object);
      }
    }

    FlutterMemoryAllocations.instance.addListener(listener);
    KSheetToastHost.show(
      tester.element(find.text('content')),
      'Xong.',
      actionLabel: 'Hoàn tác',
      onAction: () {},
    );
    FlutterMemoryAllocations.instance.removeListener(listener);
    expect(made, 2);
    expect(alive, isEmpty);
    await tester.pumpAndSettle();
  });
}
