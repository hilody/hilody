import 'dart:async';

import 'package:flutter/services.dart';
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

  for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
    final target = platform == TargetPlatform.android ? 48.0 : 40.0;
    for (final tapped in ['Quét lại', 'Bài kế']) {
      testWidgets('two actions sit under the message and "$tapped" closes the '
          'bar once (${platform.name})', (tester) async {
        final calls = <String>[];
        var closed = 0;
        final messenger = await _pumpMessenger(tester);
        showAppSnackBarOn(
          messenger,
          'Removed',
          actionLabel: 'Quét lại',
          onAction: () => calls.add('Quét lại'),
          secondActionLabel: 'Bài kế',
          onSecondAction: () => calls.add('Bài kế'),
          onClosedWithoutAction: () => closed++,
          persistent: true,
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle();

        final message = tester.getRect(find.text('Removed'));
        final first = tester.getRect(_button('Quét lại'));
        final second = tester.getRect(_button('Bài kế'));
        final close = tester.getRect(find.byType(KIconButton));
        expect(first.top, greaterThanOrEqualTo(message.bottom));
        expect(second.center.dy, first.center.dy);
        expect(close.center.dy, first.center.dy);
        expect(first.right, lessThanOrEqualTo(second.left));
        expect(second.right, lessThanOrEqualTo(close.left));
        expect(close.right, tester.getRect(_surface).right);
        expect(first.height, target);
        expect(second.height, target);

        await tester.tap(find.text(tapped));
        await tester.pumpAndSettle();
        expect(calls, [tapped]);
        expect(find.text('Removed'), findsNothing);
        expect(closed, 0, reason: 'closed by an action');
      }, variant: TargetPlatformVariant.only(platform));
    }
  }

  for (final order in [
    ['Quét lại', 'Bài kế'],
    ['Bài kế', 'Quét lại'],
    ['Quét lại', 'Close'],
    ['Close', 'Bài kế'],
  ]) {
    testWidgets('only the first of quick taps counts: $order', (tester) async {
      final calls = <String>[];
      final messenger = await _pumpMessenger(tester);
      final shown = showAppSnackBarOn(
        messenger,
        'Removed',
        actionLabel: 'Quét lại',
        onAction: () => calls.add('Quét lại'),
        secondActionLabel: 'Bài kế',
        onSecondAction: () => calls.add('Bài kế'),
        onClosedWithoutAction: () => calls.add('Close'),
        persistent: true,
      )!;
      SnackBarClosedReason? reason;
      unawaited(shown.closed.then((r) => reason = r));
      await tester.pumpAndSettle();
      for (final label in order) {
        await tester.tap(
          label == 'Close' ? find.byType(KIconButton) : _button(label),
          warnIfMissed: false,
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(calls, [order.first]);
      expect(
        reason,
        order.first == 'Close'
            ? SnackBarClosedReason.dismiss
            : SnackBarClosedReason.action,
      );
    });
  }

  testWidgets('a screen reader tap on an action with its own name closes the '
      'bar too', (tester) async {
    final semantics = tester.ensureSemantics();
    final calls = <String>[];
    final messenger = await _pumpMessenger(tester);
    showAppSnackBarOn(
      messenger,
      'Removed',
      actionLabel: 'Quét lại',
      actionSemanticsLabel: 'Quét lại nhạc',
      onAction: () => calls.add('Quét lại'),
      persistent: true,
    );
    await tester.pumpAndSettle();
    final action = find.semantics.byLabel('Quét lại nhạc');
    expect(
      action.evaluate().single.rect.width,
      lessThan(tester.getSize(find.byType(SnackBar)).width / 2),
      reason: 'the button is named, not the whole bar',
    );
    tester.semantics.tap(action);
    await tester.pumpAndSettle();
    expect(calls, ['Quét lại']);
    expect(find.text('Removed'), findsNothing);
    semantics.dispose();
  });

  for (final size in [const Size(360, 640), const Size(640, 360)]) {
    testWidgets('two actions fit at ${size.width.round()}x'
        '${size.height.round()} with 200 % text', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final messenger = await _pumpMessenger(tester);
      final message = 'Không tìm thấy tệp của “${'Đường về nhà ' * 3}…”.';
      showAppSnackBarOn(
        messenger,
        message,
        actionLabel: 'Quét lại',
        onAction: () {},
        secondActionLabel: 'Bài kế tiếp theo',
        onSecondAction: () {},
        persistent: true,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final surface = tester.getRect(_surface);
      for (final finder in [
        find.text(message),
        _button('Quét lại'),
        _button('Bài kế tiếp theo'),
        find.byType(KIconButton),
      ]) {
        final rect = tester.getRect(finder);
        expect(surface.intersect(rect), rect);
      }
      expect((Offset.zero & size).intersect(surface), surface);
    });
  }

  for (final actions in [0, 1, 2]) {
    testWidgets('screen readers read a bar that stays, $actions actions', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final messenger = await _pumpMessenger(tester);
      showAppSnackBarOn(
        messenger,
        'Paused message',
        actionLabel: actions > 0 ? 'Retry' : null,
        onAction: actions > 0 ? () {} : null,
        secondActionLabel: actions > 1 ? 'Next' : null,
        onSecondAction: actions > 1 ? () {} : null,
        persistent: true,
      );
      await tester.pumpAndSettle();
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.flagsCollection.isLiveRegion &&
              node.label == 'Paused message',
        ),
        findsOne,
      );
      semantics.dispose();
    });
  }

  testWidgets('a closed messenger skips the toast and runs its close', (
    tester,
  ) async {
    final messenger = await _pumpMessenger(tester);
    await tester.pumpWidget(const SizedBox());
    expect(messenger.mounted, isFalse);
    var closed = 0;

    final shown = showAppSnackBarOn(
      messenger,
      'Removed',
      onClosedWithoutAction: () => closed++,
    );

    expect(shown, isNull);
    expect(closed, 1);
  });

  testWidgets('no messenger is the same as a closed one', (tester) async {
    var closed = 0;

    final shown = showAppSnackBarOn(
      null,
      'Removed',
      onClosedWithoutAction: () => closed++,
    );

    expect(shown, isNull);
    expect(closed, 1);
  });

  testWidgets('closePersistentSnackBar takes only a persistent bar on screen', (
    tester,
  ) async {
    final messenger = await _pumpMessenger(tester);
    expect(closePersistentSnackBar(messenger), isFalse);
    showAppSnackBarOn(messenger, 'Toast');
    await tester.pumpAndSettle();
    expect(closePersistentSnackBar(messenger), isFalse, reason: '4 s toast');
    var closed = 0;
    showAppSnackBarOn(
      messenger,
      'Stays',
      onClosedWithoutAction: () => closed++,
      persistent: true,
    );
    await tester.pumpAndSettle();
    expect(closePersistentSnackBar(messenger), isTrue);
    expect(closePersistentSnackBar(messenger), isFalse, reason: 'leaving');
    await tester.pumpAndSettle();
    expect(find.text('Stays'), findsNothing);
    expect(closed, 1);
    expect(closePersistentSnackBar(messenger), isFalse);
  });

  testWidgets('a swiped away bar leaves nothing for Esc to close', (
    tester,
  ) async {
    final messenger = await _pumpMessenger(tester);
    showAppSnackBarOn(messenger, 'Stays', persistent: true);
    await tester.pumpAndSettle();
    await tester.fling(find.text('Stays'), const Offset(0, 100), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Stays'), findsNothing);
    expect(closePersistentSnackBar(messenger), isFalse);
  });

  testWidgets('Esc with the focus on a button of the bar closes it and '
      'claims the press', (tester) async {
    final messenger = await _pumpMessenger(tester);
    var action = 0;
    showAppSnackBarOn(
      messenger,
      'Stays',
      actionLabel: 'Retry',
      onAction: () => action++,
      persistent: true,
    );
    await tester.pumpAndSettle();
    Focus.of(tester.element(find.text('Retry'))).requestFocus();
    await tester.pump();
    var later = 0;
    bool goBack(KeyEvent event) {
      if (event is KeyDownEvent) KEscClaim.later(event, () => later++);
      return false;
    }

    HardwareKeyboard.instance.addHandler(goBack);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(goBack));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Stays'), findsNothing);
    expect(action, 0);
    expect(later, 0);
  });

  testWidgets('an Esc claimed by someone else leaves the bar', (tester) async {
    final messenger = await _pumpMessenger(tester);
    showAppSnackBarOn(
      messenger,
      'Stays',
      actionLabel: 'Retry',
      onAction: () {},
      persistent: true,
    );
    await tester.pumpAndSettle();
    Focus.of(tester.element(find.text('Retry'))).requestFocus();
    await tester.pump();
    bool claim(KeyEvent event) {
      if (event is KeyDownEvent) KEscClaim.take(event);
      return false;
    }

    HardwareKeyboard.instance.addHandler(claim);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(claim));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Stays'), findsOneWidget);
  });

  // The mobile shell stands its dock in the scaffold; the desktop one puts the
  // player bar in the notice's inset.
  // A system inset taller than the dock's own gap lifts the dock.
  for (final (size, dock, inset, system) in [
    (const Size(360, 320), 140.0, const EdgeInsets.fromLTRB(15, 5, 15, 8), 0.0),
    (
      const Size(360, 320),
      156.0,
      const EdgeInsets.fromLTRB(15, 5, 15, 8),
      24.0,
    ),
    (
      const Size(360, 320),
      180.0,
      const EdgeInsets.fromLTRB(15, 5, 15, 8),
      48.0,
    ),
    (const Size(800, 200), 0.0, const EdgeInsets.fromLTRB(16, 0, 16, 88), 0.0),
  ]) {
    for (final actions in [0, 1, 2]) {
      testWidgets('a long message scrolls at ${size.width.round()}x'
          '${size.height.round()} with 200 % text, $actions actions, '
          '${system.round()} dp system inset', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1
          ..padding = FakeViewPadding(bottom: system)
          ..viewPadding = FakeViewPadding(bottom: system);
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        late ScaffoldMessengerState messenger;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              snackBarTheme: SnackBarThemeData(insetPadding: inset),
            ),
            home: Builder(
              builder: (context) {
                messenger = ScaffoldMessenger.of(context);
                return Scaffold(bottomNavigationBar: SizedBox(height: dock));
              },
            ),
          ),
        );
        final message = 'Không tìm thấy tệp của ${'Đường về nhà ' * 4}.';
        showAppSnackBarOn(
          messenger,
          message,
          actionLabel: actions > 0 ? 'Lại' : null,
          onAction: actions > 0 ? () {} : null,
          secondActionLabel: actions > 1 ? 'Kế' : null,
          onSecondAction: actions > 1 ? () {} : null,
          persistent: true,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final surface = tester.getRect(_surface);
        expect(surface.top, greaterThanOrEqualTo(0));
        for (final finder in [
          if (actions > 0) _button('Lại'),
          if (actions > 1) _button('Kế'),
          find.byType(KIconButton),
        ]) {
          final rect = tester.getRect(finder);
          expect(surface.intersect(rect), rect);
        }
        final scroll = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Scrollable),
          ),
        );
        expect(scroll.position.maxScrollExtent, greaterThan(0));
      });
    }
  }
}

Finder _button(String label) => find.widgetWithText(TextButton, label);

final _surface = find
    .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
    .first;

Future<ScaffoldMessengerState> _pumpMessenger(WidgetTester tester) async {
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
  return messenger;
}
