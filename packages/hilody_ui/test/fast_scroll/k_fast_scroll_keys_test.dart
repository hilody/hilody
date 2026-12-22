import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';
import '../support/scaled_host.dart';
import 'fast_scroll_support.dart';

Future<void> _type(WidgetTester tester, String ch) async {
  final key = switch (ch) {
    's' => LogicalKeyboardKey.keyS,
    'h' => LogicalKeyboardKey.keyH,
    'a' => LogicalKeyboardKey.keyA,
    'z' => LogicalKeyboardKey.keyZ,
    'f' => LogicalKeyboardKey.keyF,
    'm' => LogicalKeyboardKey.keyM,
    '[' => LogicalKeyboardKey.bracketLeft,
    ']' => LogicalKeyboardKey.bracketRight,
    _ => throw ArgumentError(ch),
  };
  await tester.sendKeyEvent(key, character: ch);
  await tester.pump();
}

/// A search that records the prefixes it was asked and answers [row] * 10.
({List<String> calls, Future<int?> Function(String) search}) _recorder() {
  final calls = <String>[];
  return (
    calls: calls,
    search: (p) async {
      calls.add(p);
      return p.length * 100;
    },
  );
}

void main() {
  group('Home and End', () {
    testWidgets('go to the ends; with Ctrl they are left alone', (
      tester,
    ) async {
      final h = await openDesktop(tester);
      h.scroll.jumpTo(5000);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(h.scroll.offset, h.scroll.position.maxScrollExtent);
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pump();
      expect(h.scroll.offset, 0);
      h.scroll.jumpTo(5000);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(h.scroll.offset, 5000);
    });

    testWidgets('a Page key turns exactly one page, never two', (tester) async {
      final h = await openDesktop(tester, rowFocus: true);
      Focus.of(tester.element(find.byType(CustomScrollView))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      final one = h.scroll.offset;
      expect(one, greaterThan(0));
      expect(one, lessThanOrEqualTo(h.scroll.position.viewportDimension));
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pumpAndSettle();
      expect(h.scroll.offset, 0, reason: 'one press down, one press back');
    });
  });

  group('type to jump', () {
    testWidgets('jumps, shows the hint, starts over after a second', (
      tester,
    ) async {
      final r = _recorder();
      final h = await openDesktop(tester, onTypeAhead: r.search);
      await _type(tester, 's');
      await _type(tester, 'h');
      expect(r.calls, ['s', 'sh']);
      final max = h.scroll.position.maxScrollExtent;
      expect(h.scroll.offset, [h.target].offsetOf(200, max));
      expect(find.text('Jump to: sh'), findsOneWidget);
      await tester.pump(KMotion.typeAheadReset);
      expect(find.text('Jump to: sh'), findsNothing);
      await _type(tester, 'a');
      expect(r.calls.last, 'a', reason: 'the buffer was emptied');
      await tester.pump(KMotion.typeAheadReset);
    });

    testWidgets('a miss says so and keeps the list where it is', (
      tester,
    ) async {
      final h = await openDesktop(tester, onTypeAhead: (_) async => null);
      await _type(tester, 'z');
      expect(h.scroll.offset, 0);
      expect(find.text('None for: z'), findsOneWidget);
      await tester.pump(KMotion.typeAheadReset);
    });

    testWidgets('Space, Ctrl+letter and the ignored keys are left alone', (
      tester,
    ) async {
      final r = _recorder();
      await openDesktop(tester, onTypeAhead: r.search);
      await tester.sendKeyEvent(LogicalKeyboardKey.space, character: ' ');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await _type(tester, 'f');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await _type(tester, 'a');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      for (final k in ['m', '[', ']']) {
        await _type(tester, k);
      }
      expect(r.calls, isEmpty);
    });

    testWidgets('an answer for an older prefix is dropped', (tester) async {
      final slow = Completer<int?>();
      final h = await openDesktop(
        tester,
        onTypeAhead: (p) => p == 's' ? slow.future : Future.value(300),
      );
      await _type(tester, 's');
      await _type(tester, 'h');
      slow.complete(900);
      await tester.pump();
      final max = h.scroll.position.maxScrollExtent;
      expect(h.scroll.offset, [h.target].offsetOf(300, max));
      await tester.pump(KMotion.typeAheadReset);
    });

    testWidgets('an answer that arrives after Home or End is dropped', (
      tester,
    ) async {
      final slow = Completer<int?>();
      final h = await openDesktop(tester, onTypeAhead: (p) => slow.future);
      await _type(tester, 's');
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      slow.complete(300);
      await tester.pump();
      expect(h.scroll.offset, h.scroll.position.maxScrollExtent);
      await tester.pump(KMotion.typeAheadReset);
    });

    testWidgets('an answer that arrives after dispose is dropped', (
      tester,
    ) async {
      final late = Completer<int?>();
      final r = _recorder();
      await openDesktop(
        tester,
        onTypeAhead: (p) {
          r.calls.add(p);
          return late.future;
        },
      );
      await _type(tester, 's');
      await tester.pumpWidget(const SizedBox());
      late.complete(5);
      await tester.pump();
      expect(tester.takeException(), isNull);
      await _type(tester, 'h');
      expect(r.calls, ['s'], reason: 'the handler left with the widget');
    });

    testWidgets('after a jump of 10k rows typing goes on', (tester) async {
      final h = await openDesktop(
        tester,
        rows: 10000,
        onTypeAhead: (p) async => p.length == 1 ? 9000 : 9500,
      );
      await _type(tester, 'z');
      final max = h.scroll.position.maxScrollExtent;
      expect(h.scroll.offset, [h.target].offsetOf(9000, max));
      await _type(tester, 'z');
      expect(h.scroll.offset, [h.target].offsetOf(9500, max));
      await tester.pump(KMotion.typeAheadReset);
    });
  });

  group('focus after a jump', () {
    testWidgets('moves to the row when it registered', (tester) async {
      await openDesktop(
        tester,
        rows: 2000,
        rowFocus: true,
        onTypeAhead: (_) async => 1000,
      );
      await _type(tester, 's');
      await tester.pump();
      await tester.pump();
      // The row's own node, not the button inside it.
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'row 1000');
      expect(byFastScrollRing, findsNothing);
      await tester.pump(KMotion.typeAheadReset);
    });

    testWidgets(
      'without row focus the list holds it and a ring marks the row',
      (tester) async {
        await openDesktop(tester, rows: 2000, onTypeAhead: (_) async => 1000);
        await _type(tester, 's');
        for (var i = 0; i < 12; i++) {
          await tester.pump();
        }
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'KFastScroller');
        expect(byFastScrollRing, findsOneWidget);
        await tester.pump(KMotion.typeAheadReset);
      },
    );
  });

  group('when the keys must not fire', () {
    Future<List<String>> setup(
      WidgetTester tester, {
      Widget Function(Widget)? wrap,
    }) async {
      final r = _recorder();
      await openDesktop(tester, onTypeAhead: r.search, wrap: wrap);
      return r.calls;
    }

    testWidgets('a text field has focus', (tester) async {
      final calls = await setup(
        tester,
        wrap: (page) => Column(
          children: [
            const Material(
              child: SizedBox(width: 300, child: TextField(autofocus: true)),
            ),
            Expanded(child: page),
          ],
        ),
      );
      await tester.pump();
      await _type(tester, 's');
      expect(calls, isEmpty);
    });

    testWidgets('a dialog is open, and again once it closes', (tester) async {
      final calls = await setup(tester);
      final context = tester.element(find.byType(KFastScroller));
      unawaited(
        showGeneralDialog<void>(
          context: context,
          barrierDismissible: true,
          barrierLabel: 'close',
          pageBuilder: (_, _, _) => const Center(child: Text('Sure?')),
        ),
      );
      await tester.pumpAndSettle();
      await _type(tester, 's');
      expect(calls, isEmpty);
      Navigator.of(tester.element(find.text('Sure?'))).pop();
      await tester.pumpAndSettle();
      await _type(tester, 's');
      expect(calls, ['s']);
      await tester.pump(KMotion.typeAheadReset);
    });

    testWidgets('another page is pushed over it', (tester) async {
      final calls = await setup(tester);
      final context = tester.element(find.byType(KFastScroller));
      unawaited(
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
      );
      await tester.pumpAndSettle();
      await _type(tester, 's');
      expect(calls, isEmpty);
    });

    testWidgets('the page is a hidden tab (tickers off)', (tester) async {
      final calls = await setup(
        tester,
        wrap: (page) => TickerMode(enabled: false, child: page),
      );
      await _type(tester, 's');
      expect(calls, isEmpty);
    });

    testWidgets('Ctrl+F is not taken', (tester) async {
      final calls = await setup(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final handled = await tester.sendKeyEvent(
        LogicalKeyboardKey.keyF,
        character: 'f',
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(calls, isEmpty);
      expect(handled, isFalse);
    });
  });

  group('hidden or taken over', () {
    testWidgets('a page under Offstage ignores typing and End', (tester) async {
      final r = _recorder();
      await openDesktop(
        tester,
        onTypeAhead: r.search,
        wrap: (page) => Offstage(child: ExcludeFocus(child: page)),
      );
      await _type(tester, 's');
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(r.calls, isEmpty);
    });

    testWidgets('a dialog that opens while the search runs keeps focus', (
      tester,
    ) async {
      final slow = Completer<int?>();
      final h = await openDesktop(tester, onTypeAhead: (_) => slow.future);
      await _type(tester, 's');
      final context = tester.element(find.byType(KFastScroller));
      unawaited(
        showGeneralDialog<void>(
          context: context,
          barrierDismissible: true,
          barrierLabel: 'close',
          pageBuilder: (_, _, _) => const Center(child: Text('Sure?')),
        ),
      );
      await tester.pumpAndSettle();
      slow.complete(500);
      await tester.pump();
      expect(h.scroll.offset, 0, reason: 'the late answer did not jump');
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('KFastScroller'),
      );
    });

    testWidgets('a failing search is reported and typing goes on', (
      tester,
    ) async {
      final errors = <FlutterErrorDetails>[];
      final old = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = old);
      await openDesktop(
        tester,
        onTypeAhead: (p) async => p == 's' ? throw StateError('db') : 10,
      );
      await _type(tester, 's');
      expect(errors, hasLength(1));
      expect(errors.single.exception, isA<StateError>());
      await tester.pump(KMotion.typeAheadReset);
      await _type(tester, 'a');
      expect(errors, hasLength(1));
      await tester.pump(KMotion.typeAheadReset);
    });

    testWidgets(
      'Home and End stay with a widget that has focus and uses them',
      (tester) async {
        final h = await openDesktop(
          tester,
          wrap: (page) => Column(
            children: [
              Focus(
                autofocus: true,
                onKeyEvent: (_, _) => KeyEventResult.ignored,
                child: const SizedBox(height: 10),
              ),
              Expanded(child: page),
            ],
          ),
        );
        h.scroll.jumpTo(5000);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pump();
        expect(h.scroll.offset, 5000);
      },
    );
  });

  testWidgets('of two scrollers on screen the later one answers', (
    tester,
  ) async {
    final first = _recorder();
    final second = _recorder();
    useWindow(tester, desktopWindow);
    final scrolls = [ScrollController(), ScrollController()];
    for (final s in scrolls) {
      addTearDown(s.dispose);
    }
    await tester.pumpWidget(
      scaledHost(
        Row(
          children: [
            Expanded(
              child: fastPage(
                scroll: scrolls[0],
                target: KFastScrollTargetController(),
                onTypeAhead: first.search,
              ),
            ),
            Expanded(
              child: fastPage(
                scroll: scrolls[1],
                target: KFastScrollTargetController(),
                onTypeAhead: second.search,
              ),
            ),
          ],
        ),
      ),
    );
    await _type(tester, 's');
    expect(first.calls, isEmpty);
    expect(second.calls, ['s']);
    await tester.pump(KMotion.typeAheadReset);
  });

  testWidgets('200 % text: the hint fits', (tester) async {
    await openDesktop(tester, textScale: 2, onTypeAhead: (_) async => 10);
    await _type(tester, 's');
    expect(find.text('Jump to: s'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(KMotion.typeAheadReset);
  });
}
