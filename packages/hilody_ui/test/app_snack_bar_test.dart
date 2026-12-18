import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/finders.dart';
import 'support/host.dart';

Widget _opener({
  required VoidCallback onAction,
  required VoidCallback onClosed,
  bool viaMessenger = false,
  bool persistent = false,
  String? actionLabel = 'Undo',
}) => Builder(
  builder: (context) => Column(
    children: [
      TextButton(
        onPressed: () => viaMessenger
            ? showAppSnackBarOn(
                ScaffoldMessenger.of(context),
                'Removed',
                actionLabel: actionLabel,
                onAction: actionLabel == null ? null : onAction,
                onClosedWithoutAction: onClosed,
                persistent: persistent,
              )
            : showAppSnackBar(
                context,
                'Removed',
                actionLabel: actionLabel,
                onAction: actionLabel == null ? null : onAction,
                onClosedWithoutAction: onClosed,
                persistent: persistent,
              ),
        child: const Text('go'),
      ),
      TextButton(
        onPressed: () => showAppSnackBar(context, 'other'),
        child: const Text('other'),
      ),
    ],
  ),
);

void main() {
  for (final viaMessenger in [false, true]) {
    final via = viaMessenger ? 'showAppSnackBarOn' : 'showAppSnackBar';

    testWidgets('$via: closing on timeout fires onClosedWithoutAction', (
      tester,
    ) async {
      var action = 0, closed = 0;
      await tester.pumpWidget(
        host(
          _opener(
            onAction: () => action++,
            onClosed: () => closed++,
            viaMessenger: viaMessenger,
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(closed, 0, reason: 'still showing');
      expect(find.bySemanticsLabel('Close'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Removed'), findsNothing);
      expect(closed, 1);
      expect(action, 0);
    });

    testWidgets('$via: the action does not fire it', (tester) async {
      var action = 0, closed = 0;
      await tester.pumpWidget(
        host(
          _opener(
            onAction: () => action++,
            onClosed: () => closed++,
            viaMessenger: viaMessenger,
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(action, 1);
      expect(closed, 0);
    });

    testWidgets('$via: being replaced by another snack bar fires it', (
      tester,
    ) async {
      var closed = 0;
      await tester.pumpWidget(
        host(
          _opener(
            onAction: () {},
            onClosed: () => closed++,
            viaMessenger: viaMessenger,
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('other'));
      await tester.pumpAndSettle();
      expect(closed, 1);
    });

    testWidgets('$via: persistent stays past 4 s and closes on close button', (
      tester,
    ) async {
      var action = 0, closed = 0;
      await tester.pumpWidget(
        host(
          _opener(
            onAction: () => action++,
            onClosed: () => closed++,
            viaMessenger: viaMessenger,
            persistent: true,
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('Removed'), findsOneWidget);
      expect(closed, 0);
      final closeButton = find.bySemanticsLabel('Close');
      expect(closeButton, findsOneWidget);
      await tester.tap(closeButton);
      await tester.pumpAndSettle();
      expect(find.text('Removed'), findsNothing);
      expect(closed, 1);
      expect(action, 0);
    });

    testWidgets('$via: persistent closes on action tap', (tester) async {
      var action = 0, closed = 0;
      await tester.pumpWidget(
        host(
          _opener(
            onAction: () => action++,
            onClosed: () => closed++,
            viaMessenger: viaMessenger,
            persistent: true,
            actionLabel: 'Retry',
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('Removed'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Removed'), findsNothing);
      expect(action, 1);
      expect(closed, 0);
    });

    testWidgets('$via: persistent without an action still stays until closed', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          _opener(
            onAction: () {},
            onClosed: () {},
            viaMessenger: viaMessenger,
            persistent: true,
            actionLabel: null,
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('Removed'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Removed'), findsNothing);
    });
  }

  testWidgets('persistent close button uses KIcons.close, label Close, '
      '48 dp target on Android', (tester) async {
    await tester.pumpWidget(
      host(
        _opener(
          onAction: () {},
          onClosed: () {},
          persistent: true,
          actionLabel: 'Retry',
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byIcon(KIcons.close), findsOneWidget);
    expect(find.byIcon(Icons.close), findsNothing);
    expect(byIconButton('Close'), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(KIconButton)),
      isSemantics(label: 'Close', isButton: true, isEnabled: true),
    );
    expect(tester.getSize(find.byType(KIconButton)), const Size(48, 48));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('persistent close button uses KIcons.close, label Close, '
      '40 dp target on desktop', (tester) async {
    await tester.pumpWidget(
      host(
        _opener(
          onAction: () {},
          onClosed: () {},
          persistent: true,
          actionLabel: 'Retry',
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byIcon(KIcons.close), findsOneWidget);
    expect(find.byIcon(Icons.close), findsNothing);
    expect(byIconButton('Close'), findsOneWidget);
    expect(tester.getSize(find.byType(KIconButton)), const Size(40, 40));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a queued persistent bar behind a leaving toast is skipped '
      'when replaced', (tester) async {
    late ScaffoldMessengerState messenger;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) {
            messenger = ScaffoldMessenger.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    showAppSnackBarOn(messenger, 'Initial');
    await tester.pumpAndSettle();
    var persistentClosed = 0;
    var undoClosed = 0;
    showAppSnackBarOn(
      messenger,
      'Paused here',
      actionLabel: 'Retry',
      onAction: () {},
      onClosedWithoutAction: () => persistentClosed++,
      persistent: true,
    );
    showAppSnackBarOn(
      messenger,
      'Removed',
      actionLabel: 'Undo',
      onAction: () {},
      onClosedWithoutAction: () => undoClosed++,
    );
    await tester.pumpAndSettle();
    expect(find.text('Removed'), findsOneWidget);
    expect(find.text('Paused here'), findsNothing);
    expect(persistentClosed, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(undoClosed, 1);
  });

  testWidgets('wrapContent wraps the text; hideCurrent false keeps the one '
      'on screen', (tester) async {
    late ScaffoldMessengerState messenger;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) {
            messenger = ScaffoldMessenger.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    showAppSnackBarOn(messenger, 'first');
    await tester.pumpAndSettle();
    var closed = 0;
    messenger.showSnackBar(const SnackBar(content: Text('raw'))).closed.then((
      _,
    ) {
      closed++;
    });
    showAppSnackBarOn(
      messenger,
      'second',
      hideCurrent: false,
      wrapContent: (text) =>
          KeyedSubtree(key: const Key('wrapped'), child: text),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('first'), findsOneWidget, reason: 'not hidden');
    expect(closed, 0);
    // Shown later, inside the wrapper.
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('second'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('wrapped')),
        matching: find.text('second'),
      ),
      findsOneWidget,
    );
  });
}
