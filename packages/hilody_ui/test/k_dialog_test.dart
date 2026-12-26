import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/finders.dart';
import 'support/host.dart';
import 'support/scaled_host.dart';

Widget _opener(
  Future<Object?> Function(BuildContext) open,
  List<Object?> out,
) => Builder(
  builder: (context) => TextButton(
    onPressed: () async => out.add(await open(context)),
    child: const Text('open'),
  ),
);

double _alertWidth(WidgetTester tester) => tester
    .getSize(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first,
    )
    .width;

const _wideBody = Dialog(
  insetPadding: EdgeInsets.zero,
  child: SizedBox(key: Key('body'), width: 2000, height: 50),
);

void main() {
  group('showKDialog', () {
    testWidgets('a sheet opened from its body keeps its own width', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 900));
      await tester.pumpWidget(
        host(
          _opener(
            (c) => showKDialog<void>(
              c,
              maxWidth: 760,
              builder: (_) => Dialog(
                child: _opener(
                  (c) => showKSheet<void>(
                    c,
                    maxWidth: 460,
                    builder: (_) => const SizedBox(
                      key: Key('card'),
                      width: double.infinity,
                      height: 50,
                    ),
                  ),
                  [],
                ),
              ),
            ),
            [],
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open').last);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const Key('card'))).width, 460);
    });

    testWidgets('default width is capped at KLayout.dialog', (tester) async {
      useWindow(tester, const Size(1300, 900));
      await tester.pumpWidget(
        host(
          _opener((c) => showKDialog<void>(c, builder: (_) => _wideBody), []),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const Key('body'))).width,
        KLayout.dialog,
      );
    });

    testWidgets('maxWidth widens it', (tester) async {
      useWindow(tester, const Size(1300, 900));
      await tester.pumpWidget(
        host(
          _opener(
            (c) => showKDialog<void>(
              c,
              maxWidth: KLayout.dialogWide,
              builder: (_) => _wideBody,
            ),
            [],
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const Key('body'))).width,
        KLayout.dialogWide,
      );
    });
  });

  group('showKDialog sizing', () {
    Future<void> show(
      WidgetTester tester,
      Widget dialog, {
      double? maxWidth,
      Size size = const Size(1300, 900),
    }) async {
      useWindow(tester, size);
      await tester.pumpWidget(
        scaledHost(
          _opener(
            (c) => showKDialog<void>(
              c,
              builder: (_) => dialog,
              maxWidth: maxWidth ?? KLayout.dialog,
            ),
            [],
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('a short AlertDialog fills KLayout.dialog', (tester) async {
      await show(
        tester,
        const AlertDialog(title: Text('T'), content: Text('short')),
      );
      expect(_alertWidth(tester), KLayout.dialog);
    });

    testWidgets('a long-text AlertDialog stops at KLayout.dialog', (
      tester,
    ) async {
      await show(tester, AlertDialog(content: Text('long text ' * 200)));
      expect(_alertWidth(tester), KLayout.dialog);
    });

    testWidgets('a long-text AlertDialog stops at maxWidth', (tester) async {
      await show(
        tester,
        AlertDialog(content: Text('long text ' * 200)),
        maxWidth: KLayout.dialogWide,
      );
      expect(_alertWidth(tester), KLayout.dialogWide);
    });

    testWidgets(
      'AlertDialog with TextField keeps fixed width from empty to long input',
      (tester) async {
        await show(
          tester,
          const AlertDialog(title: Text('Link'), content: TextField()),
        );
        final emptyWidth = _alertWidth(tester);
        expect(emptyWidth, KLayout.dialog);

        await tester.enterText(find.byType(TextField), 'a' * 200);
        await tester.pump();
        expect(_alertWidth(tester), emptyWidth);
      },
    );

    testWidgets('narrow window clamps card width to window minus insets', (
      tester,
    ) async {
      await show(
        tester,
        const AlertDialog(title: Text('T'), content: Text('short')),
        size: const Size(360, 800),
      );
      expect(_alertWidth(tester), 280);
    });

    testWidgets('420 dp window fills window minus insets without shrinking', (
      tester,
    ) async {
      await show(
        tester,
        const AlertDialog(title: Text('T'), content: Text('short')),
        size: const Size(420, 800),
      );
      expect(_alertWidth(tester), 340);
    });

    for (final size in [const Size(900, 700), const Size(1200, 600)]) {
      testWidgets(
        '${size.width.toInt()}x${size.height.toInt()} window stays at KLayout.dialog',
        (tester) async {
          await show(
            tester,
            const AlertDialog(title: Text('T'), content: Text('short')),
            size: size,
          );
          expect(_alertWidth(tester), KLayout.dialog);
        },
      );
    }
  });

  group('showKFullPage', () {
    testWidgets(
      'a full page closes on Esc, also with focus on a control inside its '
      'scaffold',
      (tester) async {
        final node = FocusNode();
        addTearDown(node.dispose);
        await tester.pumpWidget(
          host(
            _opener(
              (c) => showKFullPage<void>(
                c,
                builder: (_) => Scaffold(
                  body: TextButton(
                    focusNode: node,
                    onPressed: () {},
                    child: const Text('inside'),
                  ),
                ),
              ),
              [],
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        node.requestFocus();
        await tester.pump();
        expect(node.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('inside'), findsNothing);
        expect(find.text('open'), findsOneWidget);
      },
    );
  });

  group('showKFullScreenDialog', () {
    Widget open(
      List<Object?> out, {
      bool enabled = true,
      ValueListenable<bool>? listenable,
      Future<void> Function(BuildContext)? onAction,
      Widget body = const SizedBox(height: 100, child: Text('body')),
    }) => Builder(
      builder: (outer) => _opener(
        (c) => showKFullScreenDialog<String>(
          c,
          title: 'Edit',
          closeTooltip: 'Close',
          actionLabel: 'Save',
          actionEnabled: enabled,
          actionEnabledListenable: listenable,
          onAction: () => onAction?.call(c) ?? Future<void>.value(),
          body: (_) => body,
        ),
        out,
      ),
    );

    Future<void> opened(WidgetTester tester, Widget w) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(host(w));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    TextButton action(WidgetTester tester) =>
        tester.widget<TextButton>(find.byType(TextButton).last);

    testWidgets('fills the screen with the app bar [x] title [action]', (
      tester,
    ) async {
      await opened(tester, open([]));
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('body'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(tester.getSize(find.byType(Scaffold).last), const Size(400, 800));
    });

    testWidgets('close button and Back complete with null', (tester) async {
      final out = <Object?>[];
      await opened(tester, open(out));
      await tester.tap(byIconButton('Close'));
      await tester.pumpAndSettle();
      expect(out, [null]);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(out, [null, null]);
    });

    for (final (name, body) in [
      ('nothing focused', const SizedBox(height: 100, child: Text('body'))),
      ('a focused field', const TextField(autofocus: true)),
    ]) {
      testWidgets('Esc closes it ($name)', (tester) async {
        final out = <Object?>[];
        await opened(tester, open(out, body: body));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(out, [null]);
      });
    }

    testWidgets('Esc does nothing while onAction runs', (tester) async {
      final gate = Completer<void>();
      final out = <Object?>[];
      await opened(tester, open(out, onAction: (_) => gate.future));
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Edit'), findsOneWidget);
      expect(out, isEmpty);
      gate.complete();
      await tester.pumpAndSettle();
    });

    for (final (name, close) in <(String, Future<void> Function(WidgetTester))>[
      ('Esc', (t) => t.sendKeyEvent(LogicalKeyboardKey.escape)),
      ('Back', (t) => t.binding.handlePopRoute()),
      ('the cross', (t) => t.tap(byIconButton('Close'))),
    ]) {
      testWidgets('$name right after Save, before the next frame, does '
          'nothing', (tester) async {
        final gate = Completer<void>();
        final out = <Object?>[];
        await opened(tester, open(out, onAction: (_) => gate.future));
        await tester.tap(find.text('Save'));
        await close(tester);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Edit'), findsOneWidget);
        expect(out, isEmpty);
        gate.complete();
        await tester.pumpAndSettle();
        await close(tester);
        await tester.pumpAndSettle();
        expect(out, [null], reason: 'free again once the action ended');
      });
    }

    testWidgets('Esc while the field composes is left to the input method', (
      tester,
    ) async {
      final out = <Object?>[];
      await opened(tester, open(out, body: const TextField(autofocus: true)));
      const draft = TextEditingValue(
        text: 'draft',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      );
      tester.testTextInput.updateEditingValue(draft);
      await tester.pump();
      final handled = await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(handled, isFalse, reason: 'the input method gets the key');
      expect(out, isEmpty);
      tester.testTextInput.updateEditingValue(
        draft.copyWith(composing: TextRange.empty),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(out, [null]);
    });

    testWidgets('a disabled action cannot be pressed', (tester) async {
      await opened(tester, open([], enabled: false));
      expect(action(tester).onPressed, isNull);
    });

    testWidgets('the listenable overrides actionEnabled and rebuilds', (
      tester,
    ) async {
      final enabled = ValueNotifier(false);
      addTearDown(enabled.dispose);
      await opened(tester, open([], enabled: true, listenable: enabled));
      expect(action(tester).onPressed, isNull);
      enabled.value = true;
      await tester.pump();
      expect(action(tester).onPressed, isNotNull);
      enabled.value = false;
      await tester.pump();
      expect(action(tester).onPressed, isNull);
    });

    testWidgets('the caller pops from onAction with a result', (tester) async {
      final out = <Object?>[];
      await opened(
        tester,
        open(
          out,
          onAction: (c) async => Navigator.of(c, rootNavigator: true).pop('ok'),
        ),
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(out, ['ok']);
    });

    testWidgets('while onAction runs: busy, label in semantics, close and '
        'Back blocked', (tester) async {
      final handle = tester.ensureSemantics();
      final gate = Completer<void>();
      final out = <Object?>[];
      await opened(tester, open(out, onAction: (_) => gate.future));
      final button = find.widgetWithText(TextButton, 'Save');
      final size = tester.getSize(button);
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Save').hitTestable(), findsNothing);
      expect(
        tester.getSize(
          find.ancestor(
            of: find.byType(CircularProgressIndicator),
            matching: find.byType(TextButton),
          ),
        ),
        size,
      );
      expect(find.bySemanticsLabel('Save'), findsOneWidget);
      expect(action(tester).onPressed, isNull);
      expect(
        tester.widget<KIconButton>(byIconButton('Close')).onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Edit'), findsOneWidget);
      expect(out, isEmpty);
      gate.complete();
      await tester.pump();
      expect(find.text('Save'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a throwing onAction keeps the dialog open and reports', (
      tester,
    ) async {
      await opened(
        tester,
        open([], onAction: (_) async => throw StateError('no disk')),
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final error = tester.takeException();
      expect(error, isA<StateError>());
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(action(tester).onPressed, isNotNull);
    });

    testWidgets('with the keyboard open the action stays on screen and the '
        'body scrolls', (tester) async {
      await opened(
        tester,
        open(
          [],
          body: const Column(
            children: [
              SizedBox(height: 900, child: Text('tall')),
              TextField(),
            ],
          ),
        ),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Save')).bottom, lessThan(100));
      expect(find.byType(SingleChildScrollView), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('showKDialog hosts rows inset', (tester) async {
    useWindow(tester, const Size(700, 800));
    KRowEdges? seen;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showKDialog<void>(
              context,
              builder: (_) => Builder(
                builder: (context) {
                  seen = KRowEdgesScope.maybeOf(context);
                  return const Text('content');
                },
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(seen, KRowEdges.inset);
  });

  group('confirmAction', () {
    Future<void> open(
      WidgetTester tester,
      List<Object?> out, {
      String? message,
      Widget? details,
      String? cancelLabel,
      bool destructive = false,
    }) async {
      await tester.pumpWidget(
        host(
          _opener(
            (c) => confirmAction(
              c,
              title: 'Title',
              message: message,
              details: details,
              confirmLabel: 'Go',
              cancelLabel: cancelLabel,
              destructive: destructive,
            ),
            out,
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('details sit under the message', (tester) async {
      await open(tester, [], message: 'Body', details: const Text('Extra'));
      expect(
        tester.getTopLeft(find.text('Extra')).dy,
        greaterThan(tester.getBottomLeft(find.text('Body')).dy),
      );
    });

    testWidgets('custom cancel label replaces the default', (tester) async {
      await open(tester, [], message: 'Body', cancelLabel: 'Keep editing');
      expect(find.text('Keep editing'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
    });

    testWidgets('scrim and Cancel give false, confirm gives true', (
      tester,
    ) async {
      final out = <Object?>[];
      await open(tester, out, message: 'Body');
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(out, [false, false, true]);
    });

    testWidgets('system Back closes the dialog and gives false', (
      tester,
    ) async {
      final out = <Object?>[];
      await open(tester, out, message: 'Body');
      expect(find.text('Go'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Go'), findsNothing);
      expect(out, [false]);
    });

    testWidgets('destructive uses KDestructiveButton, plain does not', (
      tester,
    ) async {
      await open(tester, [], destructive: true);
      expect(find.byType(KDestructiveButton), findsOneWidget);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      await open(tester, []);
      expect(find.byType(KDestructiveButton), findsNothing);
    });
  });

  testWidgets(
    'a notice scrolls at 200 % on a low window and closes with its button',
    (tester) async {
      useWindow(tester, const Size(640, 320));
      await tester.pumpWidget(
        host(
          _opener(
            (c) => showNotice(
              c,
              title: 'Notice',
              message: 'A long line of text. ' * 40,
            ),
            [],
          ),
          textScale: 2,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(find.text('Notice'), findsNothing);
    },
  );

  group('KHeartText', () {
    testWidgets('draws each heart as the filled icon in primary', (
      tester,
    ) async {
      await tester.pumpWidget(host(const KHeartText('A ♥ b ♥ c')));
      final icons = tester.widgetList<Icon>(find.byType(Icon)).toList();
      expect(icons, hasLength(2));
      final primary = Theme.of(tester.element(find.byType(KHeartText)))
          .colorScheme
          .primary;
      for (final icon in icons) {
        expect(icon.icon, KIcons.heartFilled);
        expect(icon.color, primary);
      }
      expect(find.bySemanticsLabel('A ♥ b ♥ c'), findsOneWidget);
    });

    testWidgets('dialog message uses it', (tester) async {
      await tester.pumpWidget(
        host(
          _opener(
            (context) => confirmAction(
              context,
              title: 'T',
              message: 'Bài đã ♥ vẫn ở lại.',
              confirmLabel: 'OK',
            ),
            [],
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byIcon(KIcons.heartFilled), findsOneWidget);
    });
  });
}
