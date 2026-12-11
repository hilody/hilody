import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/fast_scroll/k_fast_scroll_keys.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/scaled_host.dart';
import 'fast_scroll_support.dart';

/// Counts what the app's Space shortcut does: Space -> ActivateIntent.
class _Activations {
  int count = 0;

  Widget wrap(Widget page) => Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
    },
    child: Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            count++;
            return null;
          },
        ),
      },
      child: page,
    ),
  );
}

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key,
  String character,
) async {
  await tester.sendKeyEvent(key, character: character);
  await tester.pump();
}

Future<void> _space(WidgetTester tester) =>
    _key(tester, LogicalKeyboardKey.space, ' ');

/// Answers every prefix with row 10; records the prefixes.
({List<String> calls, Future<int?> Function(String) search}) _rows10() {
  final calls = <String>[];
  return (
    calls: calls,
    search: (p) async {
      calls.add(p);
      return 10;
    },
  );
}

void main() {
  Future<_Activations> open(
    WidgetTester tester,
    Future<int?> Function(String) search,
  ) async {
    final act = _Activations();
    await openDesktop(
      tester,
      rowFocus: true,
      onTypeAhead: search,
      wrap: act.wrap,
    );
    return act;
  }

  testWidgets('Space inside a type-ahead extends the name, never activates', (
    tester,
  ) async {
    final r = _rows10();
    final act = await open(tester, r.search);
    await _key(tester, LogicalKeyboardKey.keyT, 't');
    await _key(tester, LogicalKeyboardKey.keyH, 'h');
    await _key(tester, LogicalKeyboardKey.keyE, 'e');
    await tester.pump();
    // The found row holds focus: this Space would play it.
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'row 10');
    await _space(tester);
    await _key(tester, LogicalKeyboardKey.keyW, 'w');
    expect(r.calls, ['t', 'th', 'the', 'the ', 'the w']);
    expect(act.count, 0);
    expect(find.text('Jump to: the w'), findsOneWidget);
    await tester.pump(KMotion.typeAheadReset);
  });

  testWidgets('a held Space (key repeat) and its release stay swallowed', (
    tester,
  ) async {
    final r = _rows10();
    final act = await open(tester, r.search);
    await _key(tester, LogicalKeyboardKey.keyT, 't');
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space, character: ' ');
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space, character: ' ');
    await tester.pump(KMotion.typeAheadReset * 2);
    // The buffer timed out while the key is still down: repeats stay taken.
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space, character: ' ');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(act.count, 0);
    expect(r.calls, ['t', 't ']);
  });

  testWidgets('Space with nothing typed activates the focused row', (
    tester,
  ) async {
    final r = _rows10();
    final act = await open(tester, r.search);
    await _key(tester, LogicalKeyboardKey.keyT, 't');
    await tester.pump(KMotion.typeAheadReset);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'row 10');
    await _space(tester);
    expect(act.count, 1);
    expect(r.calls, ['t'], reason: 'a leading Space starts no type-ahead');
    expect(find.textContaining('Jump to'), findsNothing);
  });

  testWidgets('Space after the reset activates again', (tester) async {
    final r = _rows10();
    final act = await open(tester, r.search);
    await _key(tester, LogicalKeyboardKey.keyT, 't');
    await _space(tester);
    expect(act.count, 0);
    await tester.pump(KMotion.typeAheadReset);
    await tester.pump();
    await _space(tester);
    expect(act.count, 1);
    expect(r.calls, ['t', 't ']);
  });

  testWidgets('a leading Space on a fresh page starts no search or hint', (
    tester,
  ) async {
    final r = _rows10();
    final act = await open(tester, r.search);
    Focus.of(tester.element(find.byType(CustomScrollView))).requestFocus();
    await tester.pump();
    await _space(tester);
    expect(r.calls, isEmpty);
    expect(find.textContaining('Jump to'), findsNothing);
    expect(act.count, 1, reason: 'the shortcut still sees it');
  });

  testWidgets('with a text field focused Space is left alone', (tester) async {
    final r = _rows10();
    final act = _Activations();
    await openDesktop(
      tester,
      rowFocus: true,
      onTypeAhead: r.search,
      wrap: (page) => act.wrap(
        Column(
          children: [
            const SizedBox(width: 200, child: TextField(key: Key('field'))),
            Expanded(child: page),
          ],
        ),
      ),
    );
    await _key(tester, LogicalKeyboardKey.keyT, 't');
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    await _space(tester);
    expect(r.calls, ['t'], reason: 'the field owns the keyboard');
    expect(act.count, 1, reason: 'not swallowed by the scroller');
    await tester.pump(KMotion.typeAheadReset);
  });

  testWidgets('Shift+Space mid-type is part of the name too', (tester) async {
    final r = _rows10();
    final act = await open(tester, r.search);
    await _key(tester, LogicalKeyboardKey.keyT, 't');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _space(tester);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(r.calls, ['t', 't ']);
    expect(act.count, 0);
    await tester.pump(KMotion.typeAheadReset);
  });

  testWidgets('a taken press ends with its key-up; a later press is new', (
    tester,
  ) async {
    final r = _rows10();
    final act = await open(tester, r.search);
    await _key(tester, LogicalKeyboardKey.keyT, 't');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space, character: ' ');
    expect(KFastScrollKeys.spaceTaken, isTrue);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(
      KFastScrollKeys.spaceTaken,
      isFalse,
      reason: 'the key-up cleared it',
    );
    await tester.pump(KMotion.typeAheadReset);
    await _space(tester);
    expect(act.count, 1);
    expect(KFastScrollKeys.spaceTaken, isFalse);
  });

  testWidgets('a Space held down before typing is not taken by a later key', (
    tester,
  ) async {
    final r = _rows10();
    final act = await open(tester, r.search);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space, character: ' ');
    await _key(tester, LogicalKeyboardKey.keyT, 't');
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space, character: ' ');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(r.calls, ['t'], reason: 'the repeat belongs to an untaken press');
    expect(KFastScrollKeys.spaceTaken, isFalse);
    expect(act.count, greaterThan(0));
    await tester.pump(KMotion.typeAheadReset);
  });

  testWidgets('with two scrollers the Space goes to the one that answers', (
    tester,
  ) async {
    final first = _rows10();
    final second = _rows10();
    final act = _Activations();
    useWindow(tester, desktopWindow);
    final scrolls = [ScrollController(), ScrollController()];
    addTearDown(() {
      for (final c in scrolls) {
        c.dispose();
      }
    });
    await tester.pumpWidget(
      scaledHost(
        act.wrap(
          Column(
            children: [
              for (var i = 0; i < 2; i++)
                Expanded(
                  child: fastPage(
                    scroll: scrolls[i],
                    target: KFastScrollTargetController(),
                    onTypeAhead: (i == 0 ? first : second).search,
                    rowFocus: true,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await _key(tester, LogicalKeyboardKey.keyT, 't');
    await _space(tester);
    await _key(tester, LogicalKeyboardKey.keyW, 'w');
    expect(first.calls, isEmpty);
    expect(second.calls, ['t', 't ', 't w']);
    expect(act.count, 0);
    await tester.pump(KMotion.typeAheadReset);
  });

  group('a global Space handler that acts only while nothing is focused', () {
    int global = 0;

    // Like the shell's: registered before the scroller, acts when focus is
    // nowhere, on the root scope or on a scope.
    bool onGlobal(KeyEvent e) {
      if (e.logicalKey != LogicalKeyboardKey.space || e is KeyUpEvent) {
        return false;
      }
      final f = FocusManager.instance.primaryFocus;
      if (f == null || f is FocusScopeNode) global++;
      return false;
    }

    setUp(() {
      global = 0;
      HardwareKeyboard.instance.addHandler(onGlobal);
    });
    tearDown(() => HardwareKeyboard.instance.removeHandler(onGlobal));

    testWidgets('a prefix with no match, then Space: the list holds focus', (
      tester,
    ) async {
      final calls = <String>[];
      await openDesktop(
        tester,
        onTypeAhead: (p) async {
          calls.add(p);
          return null;
        },
      );
      await _key(tester, LogicalKeyboardKey.keyT, 't');
      await _space(tester);
      await _space(tester);
      expect(calls, ['t', 't ', 't  ']);
      expect(global, 0);
      await tester.pump(KMotion.typeAheadReset);
    });

    testWidgets('Space while the first search is still pending', (
      tester,
    ) async {
      final pending = Completer<int?>();
      await openDesktop(tester, onTypeAhead: (_) => pending.future);
      await _key(tester, LogicalKeyboardKey.keyT, 't');
      await _space(tester);
      expect(global, 0);
      pending.complete(null);
      await tester.pump();
      await tester.pump(KMotion.typeAheadReset);
    });

    testWidgets('Space with nothing typed and no focus keeps its action', (
      tester,
    ) async {
      final r = _rows10();
      await openDesktop(tester, onTypeAhead: r.search);
      await _space(tester);
      expect(global, 1);
      expect(r.calls, isEmpty);
    });
  });
}
