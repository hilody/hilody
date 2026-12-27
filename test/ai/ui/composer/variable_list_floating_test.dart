import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/ai/ui/chat_surface.dart';
import 'package:hilody/src/ai/ui/composer/variable_list.dart';
import 'package:hilody/src/ai/ui/empty_states.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/chat_ui_support.dart';
import 'composer_harness.dart';

const _phone = Size(400, 800);
const _desktop = Size(1280, 800);

class _Chat {
  int dismissed = 0;

  /// How far the whole chat is pulled down.
  final pulled = ValueNotifier<double>(0);
}

/// The chat below a 56 dp header, inside what closes it on Esc.
Future<_Chat> _pump(
  WidgetTester tester, {
  Size size = _desktop,
  bool reduceMotion = false,
  Widget? beside,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final chat = _Chat();
  final session = FakeChatSession();
  final container = ProviderContainer(
    overrides: [
      ...chatUiOverrides(session: session, plugins: [chatPlugin()]),
      chatHostProvider.overrideWithValue(RecordingChatHost()),
    ],
  );
  addTearDown(container.dispose);
  container
      .read(fakeChatBindingProvider.notifier)
      .set(installId: 'p1', model: 'm1');
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(height: 56, child: beside),
              Expanded(
                child: KModalEscScope(
                  onDismiss: () => chat.dismissed++,
                  child: ValueListenableBuilder(
                    valueListenable: chat.pulled,
                    builder: (context, dy, child) => Transform.translate(
                      offset: Offset(0, dy),
                      child: child,
                    ),
                    child: const ChatSurface(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return chat;
}

Future<void> _open(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField), '{{');
  await tester.pumpAndSettle();
}

Rect _list(WidgetTester tester) => tester.getRect(find.byType(VariableList));

/// The message box: the nearest rounded surface around the field.
Rect _box(WidgetTester tester) => tester.getRect(
  find
      .ancestor(of: find.byType(TextField), matching: find.byType(DecoratedBox))
      .last,
);

Color _tint(WidgetTester tester, String row) => tester
    .widget<Material>(
      find.ancestor(of: find.text(row), matching: find.byType(Material)).first,
    )
    .color!;

void main() {
  for (final (name, size) in [('phone', _phone), ('desktop', _desktop)]) {
    testWidgets('the list floats over the chat, as wide as the message box, '
        'and a tap on a row chooses it on $name', (tester) async {
      await _pump(tester, size: size);
      // The phone's idle box is one line: open it first.
      await focusComposer(tester);
      final before = tester.getRect(find.byType(TextField));
      final greeting = tester.getRect(find.byType(ChatEmptyGreeting));
      await _open(tester);
      // Nothing moved to make room.
      expect(tester.getRect(find.byType(TextField)), before);
      expect(tester.getRect(find.byType(ChatEmptyGreeting)), greeting);
      expect(
        find.ancestor(
          of: find.byWidget(
            Overlay.of(tester.element(find.byType(VariableList))).widget,
          ),
          matching: find.byType(ChatSurface),
        ),
        findsOneWidget,
      );
      final list = _list(tester);
      final composer = tester.getRect(find.byType(TextField));
      expect(list.bottom, lessThan(composer.top));
      expect(list.left, before.left - KSpace.x3);
      expect(list.right, size.width - KSpace.x3);

      await tester.tap(find.text('{{now_playing}}'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '{{now_playing}}',
      );
      expect(find.byType(VariableList), findsNothing);
    });
  }

  testWidgets('a tap outside closes the list and still reaches what it hit', (
    tester,
  ) async {
    await _pump(tester, size: _phone);
    await _open(tester);
    await tester.tap(optionsButton);
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsNothing);
    // The options panel opened from the same tap.
    expect(find.byType(SelectionRow), findsWidgets);
  });

  testWidgets('a click on the list keeps the field focused and the list open', (
    tester,
  ) async {
    await _pump(tester);
    await _open(tester);
    final title = find.descendant(
      of: find.byType(VariableList),
      matching: find.textContaining('Insert a variable'),
    );
    await tester.tap(title, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
  });

  testWidgets('a click into another text field closes the list', (
    tester,
  ) async {
    await _pump(tester, beside: const TextField(key: Key('other')));
    await tester.enterText(find.byType(TextField).last, '{{');
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsOneWidget);
    await tester.tap(
      find.byKey(const Key('other')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsNothing);
  });

  testWidgets('losing the focus while composing opens no list', (tester) async {
    await _pump(tester, beside: const TextField(key: Key('other')));
    await tester.enterText(find.byType(TextField).last, '');
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '{{no',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 2, end: 4),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('other')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsNothing);
  });

  testWidgets('a press begun over a closed list leaves the next one open', (
    tester,
  ) async {
    // Desktop: on the phone shell lifting that finger is a tap outside, which
    // takes the focus, and the list with it.
    await _pump(tester);
    await _open(tester);
    final held = await tester.startGesture(const Offset(200, 80));
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsNothing);
    await _open(tester);
    await held.up();
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsOneWidget);
  });

  testWidgets('a drag or a cancelled press outside leaves the list open', (
    tester,
  ) async {
    await _pump(tester, size: _phone);
    await _open(tester);
    const outside = Offset(200, 80);
    await tester.dragFrom(outside, const Offset(0, 60));
    final cancelled = await tester.startGesture(outside);
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsOneWidget);
    final held = await tester.startGesture(outside);
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsOneWidget);
    await held.up();
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsNothing);
  });

  for (final (name, keys) in [
    ('up then Tab', [LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.tab]),
    (
      'down then Enter',
      [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.enter],
    ),
  ]) {
    testWidgets('$name with no row tinted takes the first one', (tester) async {
      await _pump(tester, size: _phone);
      await _open(tester);
      for (final key in keys) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '{{now_playing}}',
      );
    });
  }

  testWidgets('one Esc closes the list and not the chat, the next one the '
      'chat', (tester) async {
    final chat = await _pump(tester);
    await _open(tester);
    var back = 0;
    bool goBack(KeyEvent event) {
      if (event is KeyDownEvent) KEscClaim.later(event, () => back++);
      return false;
    }

    HardwareKeyboard.instance.addHandler(goBack);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(goBack));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsNothing);
    expect(chat.dismissed, 0);
    expect(back, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(chat.dismissed, 1);
  });

  testWidgets('a short window keeps the list inside the chat', (tester) async {
    await _pump(tester, size: const Size(1280, 340));
    await _open(tester);
    expect(tester.takeException(), isNull);
    expect(_list(tester).top, greaterThanOrEqualTo(56));
    expect(_list(tester).bottom, _box(tester).top - 6);
  });

  testWidgets('the open keyboard shrinks the list and it follows the box', (
    tester,
  ) async {
    await _pump(tester, size: _phone);
    await _open(tester);
    final tall = _list(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 450);
    await tester.pumpAndSettle();
    final short = _list(tester);
    expect(short.height, lessThan(tall.height));
    expect(short.top, greaterThanOrEqualTo(56));
    expect(short.bottom, _box(tester).top - 6);
  });

  testWidgets('the list goes with the chat when the page is pulled down', (
    tester,
  ) async {
    final chat = await _pump(tester, size: _phone);
    await _open(tester);
    final rest = _list(tester);
    chat.pulled.value = 120;
    await tester.pumpAndSettle();
    expect(_list(tester), rest.shift(const Offset(0, 120)));
  });

  testWidgets('Enter on the phone chooses a row only once one is tinted', (
    tester,
  ) async {
    await _pump(tester, size: _phone);
    await _open(tester);
    String text() =>
        tester.widget<TextField>(find.byType(TextField)).controller!.text;
    // Not consumed: the key goes on to the input method.
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
    await tester.pumpAndSettle();
    expect(text(), isNot(contains('}}')));
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(text(), contains('}}'));
  });

  testWidgets('no row is tinted on the phone until an arrow key', (
    tester,
  ) async {
    await _pump(tester, size: _phone);
    await _open(tester);
    expect(_tint(tester, '{{now_playing}}'), Colors.transparent);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_tint(tester, '{{now_playing}}'), isNot(Colors.transparent));
  });

  testWidgets('the first row is tinted on desktop', (tester) async {
    await _pump(tester);
    await _open(tester);
    expect(_tint(tester, '{{now_playing}}'), isNot(Colors.transparent));
  });

  double opacity(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find
            .ancestor(
              of: find.byType(VariableList),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;

  testWidgets('with animations off the list appears and goes at once', (
    tester,
  ) async {
    await _pump(tester, reduceMotion: true);
    await tester.enterText(find.byType(TextField), '{{');
    await tester.pump();
    expect(opacity(tester), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(VariableList), findsNothing);
  });

  testWidgets('the list fades in and out otherwise', (tester) async {
    await _pump(tester);
    await tester.enterText(find.byType(TextField), '{{');
    await tester.pump();
    expect(opacity(tester), lessThan(1));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(VariableList), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(VariableList), findsNothing);
  });
}
